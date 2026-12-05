import {
  AndroidConfig,
  ConfigPlugin,
  withAndroidManifest,
  withDangerousMod,
  withMainApplication,
  withProjectBuildGradle,
} from '@expo/config-plugins';
import * as fs from 'fs';
import * as path from 'path';

import {
  MIN_SDK_VERSION,
  REQUIRED_KOTLIN_VERSION,
  TrustPinPluginError,
  TrustPinPluginProps,
  usesInlineCredentials,
} from './types';

export const ASSET_FILE_NAME = 'trustpin.json';
export const ALLOW_NON_OEM_IMAGES_KEY = 'cloud.trustpin.android.allowNonOemImages';

/** Builds the asset file the native `fromAssets` loader reads. */
export function buildAssetJson(props: TrustPinPluginProps): string {
  const config: Record<string, string> = {
    organization_id: props.organizationId!,
    project_id: props.projectId!,
    public_key: props.publicKey!,
  };
  if (props.mode) {
    config.mode = props.mode;
  }
  if (props.configurationUrl) {
    config.configuration_url = props.configurationUrl;
  }
  if (props.embeddedConfigurationFile) {
    // The native loader resolves this as an asset name, so only the file name
    // travels into the JSON.
    config.embedded_configuration_asset = path.basename(props.embeddedConfigurationFile);
  }
  return `${JSON.stringify(config, null, 2)}\n`;
}

/**
 * Inserts the native startup call during Android app bootstrap, before the JS
 * runtime comes online. This is idempotent across prebuilds.
 */
export function addStartCall(contents: string, logLevel?: string): string {
  if (contents.includes('TrustPinReactNative.start(')) {
    return contents;
  }

  const call = logLevel
    ? `TrustPinReactNative.start(this, "${logLevel}")`
    : 'TrustPinReactNative.start(this)';

  const withImport = contents.includes('import cloud.trustpin.reactnative.TrustPinReactNative')
    ? contents
    : contents.replace(
        /(^import [^\n]+\n)(?![\s\S]*^import )/m,
        `$1import cloud.trustpin.reactnative.TrustPinReactNative\n`,
      );

  const onCreate = /(override fun onCreate\(\) \{\n)/;
  if (!onCreate.test(withImport)) {
    throw new TrustPinPluginError(
      'could not find onCreate() in MainApplication. ' +
        `Add "${call}" as its first statement, before loadReactNative(this).`,
    );
  }

  return withImport.replace(
    onCreate,
    `$1    // Native startup hook for TrustPin.\n` +
      `    ${call}\n\n`,
  );
}

/**
 * Parses a Kotlin version such as `2.2.0`, `2.3` or `2.2.0-RC`. Returns
 * undefined for anything else (a Gradle property reference, a typo).
 */
function parseKotlinVersion(
  version: string,
): { numbers: [number, number, number]; preRelease?: string } | undefined {
  const match = /^(\d+)\.(\d+)(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?$/.exec(version.trim());
  if (!match) {
    return undefined;
  }
  return {
    numbers: [Number(match[1]), Number(match[2]), Number(match[3] ?? 0)],
    preRelease: match[4],
  };
}

/**
 * Whether `version` is at least the Kotlin floor. A pre-release of the floor
 * itself (`2.2.0-RC`) is below it. Undefined when `version` cannot be parsed.
 */
export function meetsKotlinFloor(version: string): boolean | undefined {
  const parsed = parseKotlinVersion(version);
  const floor = parseKotlinVersion(REQUIRED_KOTLIN_VERSION)!;
  if (!parsed) {
    return undefined;
  }
  for (const [index, value] of parsed.numbers.entries()) {
    const floorValue = floor.numbers[index] ?? 0;
    if (value !== floorValue) {
      return value > floorValue;
    }
  }
  return parsed.preRelease === undefined;
}

/**
 * The Kotlin version to write where the app currently has `current`: the floor
 * when unset or lower, otherwise the app's own version. The plugin only ever
 * raises Kotlin; an unparseable value is left alone with a warning, and the
 * library's build-time check still enforces the floor.
 */
function raiseKotlinVersion(current: string | undefined, where: string): string {
  if (current === undefined) {
    return REQUIRED_KOTLIN_VERSION;
  }
  const meets = meetsKotlinFloor(current);
  if (meets === undefined) {
    console.warn(
      `@trustpin/react-native: could not parse the Kotlin version "${current}" in ${where}; ` +
        `leaving it unchanged. The TrustPin Kotlin SDK requires Kotlin ${REQUIRED_KOTLIN_VERSION} ` +
        'or newer, and the build fails if the resolved version is lower.',
    );
    return current;
  }
  if (!meets) {
    console.warn(
      `@trustpin/react-native: raising Kotlin from ${current} to ${REQUIRED_KOTLIN_VERSION} in ` +
        `${where}, the minimum required by the TrustPin Kotlin SDK.`,
    );
    return REQUIRED_KOTLIN_VERSION;
  }
  return current;
}

/**
 * The `android.kotlinVersion` an app declares through expo-build-properties,
 * if any. Expo applies it only where build.gradle leaves the version unset,
 * so the plugin has to honour it rather than pin the floor over it.
 */
export function declaredKotlinVersion(config: {
  plugins?: Parameters<ConfigPlugin>[0]['plugins'];
}): string | undefined {
  for (const entry of config.plugins ?? []) {
    if (!Array.isArray(entry) || entry[0] !== 'expo-build-properties') {
      continue;
    }
    const version = (entry[1] as { android?: { kotlinVersion?: unknown } } | undefined)?.android
      ?.kotlinVersion;
    if (typeof version === 'string' && version.trim() !== '') {
      return version.trim();
    }
  }
  return undefined;
}

const KOTLIN_CLASSPATH = /classpath\(["']org\.jetbrains\.kotlin:kotlin-gradle-plugin(?::([^"']+))?["']\)/;
const EXT_KOTLIN_VERSION = /kotlinVersion\s*=\s*["']([^"']+)["']/;

/**
 * Raises the Kotlin toolchain and the Android floor in the root build.gradle.
 *
 * Both are requirements of the native SDK rather than preferences: the Kotlin
 * SDK ships 2.3 metadata that React Native's default 2.1.20 toolchain cannot
 * read (2.2.0 is the oldest that can), and the SDK's own floor is minSdk 25.
 * Neither is ever lowered: an app already on a newer Kotlin or a higher minSdk
 * keeps it.
 *
 * `declaredKotlin` is the app's expo-build-properties `android.kotlinVersion`,
 * which counts as the app's version wherever build.gradle sets none.
 */
export function patchProjectBuildGradle(contents: string, declaredKotlin?: string): string {
  let next = contents;

  // The version-less classpath resolves to React Native's pinned Kotlin plugin,
  // which cannot read the native SDK's metadata; ext.kotlinVersion does not
  // override it, so the version has to be on the classpath itself.
  let classpathKotlin: string | undefined;
  next = next.replace(KOTLIN_CLASSPATH, (_match, current: string | undefined) => {
    classpathKotlin = raiseKotlinVersion(current ?? declaredKotlin, 'the Kotlin Gradle plugin classpath');
    return `classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:${classpathKotlin}")`;
  });

  if (/minSdkVersion\s*=\s*(\d+)/.test(next)) {
    // Bare React Native declares the floor in the buildscript ext block.
    next = next.replace(/minSdkVersion\s*=\s*(\d+)/, (match, value) => {
      const current = Number(value);
      if (current >= MIN_SDK_VERSION) {
        return match;
      }
      console.warn(
        `@trustpin/react-native: raising minSdkVersion from ${current} to ` +
          `${MIN_SDK_VERSION}, the floor required by the TrustPin Kotlin SDK.`,
      );
      return `minSdkVersion = ${MIN_SDK_VERSION}`;
    });
    next = next.replace(
      EXT_KOTLIN_VERSION,
      (_match, current: string) =>
        `kotlinVersion = "${raiseKotlinVersion(current, 'ext.kotlinVersion')}"`,
    );
  } else {
    // Expo's template has no ext block: the expo-root-project plugin fills in
    // defaults, but only for properties that are not already set. Declaring
    // the floor before that plugin applies is therefore what takes effect.
    const anchor = /^apply plugin: ["']expo-root-project["']/m;
    if (!anchor.test(next)) {
      throw new TrustPinPluginError(
        `could not raise minSdkVersion to ${MIN_SDK_VERSION} in android/build.gradle: ` +
          'no ext.minSdkVersion and no expo-root-project plugin to anchor to. ' +
          'Set minSdkVersion manually.',
      );
    }
    console.warn(
      `@trustpin/react-native: pinning minSdkVersion to ${MIN_SDK_VERSION}, ` +
        'the floor required by the TrustPin Kotlin SDK.',
    );
    // Matches the classpath version, which has already been raised (or kept).
    const extKotlin =
      classpathKotlin ?? raiseKotlinVersion(declaredKotlin, 'expo-build-properties android.kotlinVersion');
    next = next.replace(
      anchor,
      `ext {\n` +
        `    // Required by the TrustPin Kotlin SDK. Declared before\n` +
        `    // expo-root-project, whose defaults only apply to unset values.\n` +
        `    minSdkVersion = ${MIN_SDK_VERSION}\n` +
        `    // Must match the Kotlin plugin on the classpath: Expo derives its KSP\n` +
        `    // version from this value, and a mismatch breaks annotation processing.\n` +
        `    kotlinVersion = "${extKotlin}"\n` +
        `}\n\n$&`,
    );
  }

  return next;
}

const withTrustPinAsset: ConfigPlugin<TrustPinPluginProps> = (config, props) =>
  withDangerousMod(config, [
    'android',
    async modConfig => {
      const projectRoot = modConfig.modRequest.projectRoot;
      const assetsDir = path.join(
        modConfig.modRequest.platformProjectRoot,
        'app/src/main/assets',
      );

      const contents = usesInlineCredentials(props)
        ? buildAssetJson(props)
        : readUserConfigFile(projectRoot, props.android!.configFile!);

      fs.mkdirSync(assetsDir, { recursive: true });
      fs.writeFileSync(path.join(assetsDir, ASSET_FILE_NAME), contents);

      // Gradle bundles everything under assets/ into the APK, so copying the
      // signed configuration here is all the native asset loader needs.
      if (props.embeddedConfigurationFile) {
        const source = path.resolve(projectRoot, props.embeddedConfigurationFile);
        if (!fs.existsSync(source)) {
          throw new TrustPinPluginError(`embeddedConfigurationFile not found: ${source}`);
        }
        fs.copyFileSync(source, path.join(assetsDir, path.basename(source)));
      }
      return modConfig;
    },
  ]);

function readUserConfigFile(projectRoot: string, configFile: string): string {
  const source = path.resolve(projectRoot, configFile);
  if (!fs.existsSync(source)) {
    throw new TrustPinPluginError(`configFile not found: ${source}`);
  }
  return fs.readFileSync(source, 'utf8');
}

const withInitCall: ConfigPlugin<TrustPinPluginProps> = (config, props) =>
  withMainApplication(config, modConfig => {
    if (modConfig.modResults.language !== 'kt') {
      throw new TrustPinPluginError(
        `expected a Kotlin MainApplication, found "${modConfig.modResults.language}".`,
      );
    }
    modConfig.modResults.contents = addStartCall(modConfig.modResults.contents, props.logLevel);
    return modConfig;
  });

const withToolchainPins: ConfigPlugin = config =>
  withProjectBuildGradle(config, modConfig => {
    if (modConfig.modResults.language !== 'groovy') {
      throw new TrustPinPluginError(
        'expected a Groovy android/build.gradle; set Kotlin ' +
          `${REQUIRED_KOTLIN_VERSION} or newer and minSdk ${MIN_SDK_VERSION} or higher manually.`,
      );
    }
    modConfig.modResults.contents = patchProjectBuildGradle(
      modConfig.modResults.contents,
      declaredKotlinVersion(modConfig),
    );
    return modConfig;
  });

const withAllowNonOemImages: ConfigPlugin<TrustPinPluginProps> = (config, props) =>
  withAndroidManifest(config, modConfig => {
    if (!props.android?.allowNonOemImages) {
      return modConfig;
    }
    const application = AndroidConfig.Manifest.getMainApplicationOrThrow(modConfig.modResults);
    AndroidConfig.Manifest.addMetaDataItemToMainApplication(
      application,
      ALLOW_NON_OEM_IMAGES_KEY,
      'true',
    );
    return modConfig;
  });

export const withTrustPinAndroid: ConfigPlugin<TrustPinPluginProps> = (config, props) => {
  let next = withTrustPinAsset(config, props);
  next = withInitCall(next, props);
  next = withToolchainPins(next);
  return withAllowNonOemImages(next, props);
};
