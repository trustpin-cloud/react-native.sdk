import {
  addStartCall as addAndroidStartCall,
  buildAssetJson,
  declaredKotlinVersion,
  patchProjectBuildGradle,
} from '../android';
import { addPodfilePostInstall, addStartCall as addIosStartCall, buildPlist } from '../ios';
import { resolveProps, TrustPinPluginError } from '../types';

const CREDENTIALS = {
  organizationId: 'org-1',
  projectId: 'proj-1',
  publicKey: 'BASE64KEY==',
};

// Verbatim from the React Native 0.85 templates, so the mods are tested
// against the files they actually edit.
const APP_DELEGATE = `import UIKit
import React
import React_RCTAppDelegate
import ReactAppDependencyProvider

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
  var window: UIWindow?

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    let delegate = ReactNativeDelegate()
    return true
  }
}
`;

const MAIN_APPLICATION = `package com.example

import android.app.Application
import com.facebook.react.PackageList
import com.facebook.react.ReactNativeApplicationEntryPoint.loadReactNative

class MainApplication : Application(), ReactApplication {
  override fun onCreate() {
    super.onCreate()
    loadReactNative(this)
  }
}
`;

const PROJECT_BUILD_GRADLE = `buildscript {
    ext {
        buildToolsVersion = "36.0.0"
        minSdkVersion = 24
        compileSdkVersion = 36
        kotlinVersion = "2.1.20"
    }
    dependencies {
        classpath("com.android.tools.build:gradle")
        classpath("com.facebook.react:react-native-gradle-plugin")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin")
    }
}
`;

describe('prop validation', () => {
  it('accepts inline credentials', () => {
    expect(() => resolveProps(CREDENTIALS)).not.toThrow();
  });

  it('accepts per-platform config files instead of credentials', () => {
    expect(() =>
      resolveProps({
        ios: { configFile: './TrustPin-Info.plist' },
        android: { configFile: './trustpin.json' },
      }),
    ).not.toThrow();
  });

  it('rejects credentials and a configFile together rather than silently picking one', () => {
    expect(() => resolveProps({ ...CREDENTIALS, ios: { configFile: './x.plist' } })).toThrow(
      TrustPinPluginError,
    );
  });

  it('rejects partial credentials, naming what is missing', () => {
    expect(() => resolveProps({ organizationId: 'org-1', projectId: 'p' })).toThrow(/publicKey/);
  });

  it('rejects when a platform has neither credentials nor a file', () => {
    expect(() => resolveProps({ ios: { configFile: './x.plist' } })).toThrow(/android/);
    expect(() => resolveProps(undefined)).toThrow(TrustPinPluginError);
  });

  it('rejects an embedded configuration alongside a user-supplied config file', () => {
    expect(() =>
      resolveProps({
        embeddedConfigurationFile: './trustpin-seed.b64',
        ios: { configFile: './TrustPin-Info.plist' },
        android: { configFile: './trustpin.json' },
      }),
    ).toThrow(TrustPinPluginError);
  });

  it('accepts an embedded configuration alongside inline credentials', () => {
    expect(() =>
      resolveProps({ ...CREDENTIALS, embeddedConfigurationFile: './trustpin-seed.b64' }),
    ).not.toThrow();
  });

  it('rejects invalid enum values and non-https configuration URLs', () => {
    expect(() => resolveProps({ ...CREDENTIALS, mode: 'loose' as 'strict' })).toThrow(/mode/);
    expect(() => resolveProps({ ...CREDENTIALS, logLevel: 'verbose' as 'debug' })).toThrow(
      /logLevel/,
    );
    expect(() =>
      resolveProps({ ...CREDENTIALS, configurationUrl: 'http://cdn.example.com' }),
    ).toThrow(/https/);
  });
});

describe('generated config files', () => {
  it('writes the plist keys the native loader reads', () => {
    const plist = buildPlist({ ...CREDENTIALS, mode: 'strict' });
    expect(plist).toContain('<key>OrganizationId</key>');
    expect(plist).toContain('<string>org-1</string>');
    expect(plist).toContain('<key>PublicKey</key>');
    expect(plist).toContain('<key>Mode</key>');
    expect(plist).not.toContain('ConfigurationURL');
  });

  it('escapes XML in plist values', () => {
    const plist = buildPlist({ ...CREDENTIALS, organizationId: 'a&b<c>' });
    expect(plist).toContain('a&amp;b&lt;c&gt;');
  });

  it('points the plist at the embedded configuration by file name only', () => {
    const plist = buildPlist({
      ...CREDENTIALS,
      embeddedConfigurationFile: './config/trustpin-seed.b64',
    });
    expect(plist).toContain('<key>EmbeddedConfigurationFile</key>');
    // The native loader resolves a resource name in the bundle, not a path.
    expect(plist).toContain('<string>trustpin-seed.b64</string>');
    expect(plist).not.toContain('config/trustpin-seed.b64');
  });

  it('omits the embedded key when no file is configured', () => {
    expect(buildPlist({ ...CREDENTIALS })).not.toContain('EmbeddedConfigurationFile');
    expect(buildAssetJson({ ...CREDENTIALS })).not.toContain('embedded_configuration_asset');
  });

  it('points the Android asset JSON at the embedded configuration by file name only', () => {
    const json = JSON.parse(
      buildAssetJson({ ...CREDENTIALS, embeddedConfigurationFile: './config/trustpin-seed.b64' }),
    );
    expect(json.embedded_configuration_asset).toBe('trustpin-seed.b64');
  });

  it('writes snake_case JSON keys for Android', () => {
    const json = JSON.parse(
      buildAssetJson({ ...CREDENTIALS, configurationUrl: 'https://cdn.example.com' }),
    );
    expect(json).toEqual({
      organization_id: 'org-1',
      project_id: 'proj-1',
      public_key: 'BASE64KEY==',
      configuration_url: 'https://cdn.example.com',
    });
  });
});

// The post_install block of the Podfile Expo SDK 57 prebuild generates.
const EXPO_PODFILE = `target 'TrustPinExpoExample' do
  use_expo_modules!

  post_install do |installer|
    react_native_post_install(
      installer,
      config[:reactNativePath],
      :mac_catalyst_enabled => false,
      :ccache_enabled => ccache_enabled?(podfile_properties),
    )
  end
end
`;

describe('iOS Podfile post_install', () => {
  it('calls trustpin_post_install inside post_install', () => {
    const patched = addPodfilePostInstall(EXPO_PODFILE);
    const block = patched.slice(patched.indexOf('post_install do |installer|'));
    expect(block).toMatch(/^post_install do \|installer\|\n[\s\S]*^ {4}trustpin_post_install\(installer\)\n/m);
    expect(block.indexOf('trustpin_post_install(installer)')).toBeLessThan(block.indexOf('  end'));
    expect(patched).toContain('react_native_post_install(');
  });

  it('uses the block parameter name', () => {
    const patched = addPodfilePostInstall(EXPO_PODFILE.replace('|installer|', '|i|'));
    expect(patched).toContain('trustpin_post_install(i)');
  });

  it('is idempotent across prebuilds', () => {
    const once = addPodfilePostInstall(EXPO_PODFILE);
    expect(addPodfilePostInstall(once)).toBe(once);
    expect(once.match(/trustpin_post_install\(/g)).toHaveLength(1);
  });

  it('fails loudly when the Podfile has no post_install block', () => {
    expect(() => addPodfilePostInstall("target 'App' do\nend\n")).toThrow(TrustPinPluginError);
  });
});

describe('iOS AppDelegate injection', () => {
  it('starts pinning as the first statement of didFinishLaunchingWithOptions', () => {
    const patched = addIosStartCall(APP_DELEGATE);
    expect(patched).toContain('import TrustPinReactNative');

    const callIndex = patched.indexOf('TrustPinReactNative.start()');
    const factoryIndex = patched.indexOf('let delegate = ReactNativeDelegate()');
    expect(callIndex).toBeGreaterThan(-1);
    expect(callIndex).toBeLessThan(factoryIndex);
  });

  it('passes the log level when configured', () => {
    expect(addIosStartCall(APP_DELEGATE, 'debug')).toContain(
      'TrustPinReactNative.start(logLevel: .debug)',
    );
  });

  it('is idempotent across prebuilds', () => {
    const once = addIosStartCall(APP_DELEGATE);
    expect(addIosStartCall(once)).toBe(once);
  });

  it('fails loudly when the launch method is missing', () => {
    expect(() => addIosStartCall('import UIKit\nclass AppDelegate {}\n')).toThrow(
      TrustPinPluginError,
    );
  });
});

describe('Android MainApplication injection', () => {
  it('starts pinning before loadReactNative', () => {
    const patched = addAndroidStartCall(MAIN_APPLICATION);
    expect(patched).toContain('import cloud.trustpin.reactnative.TrustPinReactNative');

    const callIndex = patched.indexOf('TrustPinReactNative.start(this)');
    const loadIndex = patched.indexOf('loadReactNative(this)');
    expect(callIndex).toBeGreaterThan(-1);
    expect(callIndex).toBeLessThan(loadIndex);
  });

  it('passes the log level as the wire name', () => {
    expect(addAndroidStartCall(MAIN_APPLICATION, 'info')).toContain(
      'TrustPinReactNative.start(this, "info")',
    );
  });

  it('is idempotent across prebuilds', () => {
    const once = addAndroidStartCall(MAIN_APPLICATION);
    expect(addAndroidStartCall(once)).toBe(once);
  });
});

const EXPO_BUILD_GRADLE = `// Top-level build file
buildscript {
  repositories {
    google()
  }
  dependencies {
    classpath('com.android.tools.build:gradle')
    classpath("org.jetbrains.kotlin:kotlin-gradle-plugin")
  }
}

apply plugin: "expo-root-project"
apply plugin: "com.facebook.react.rootproject"
`;

describe('Android toolchain pins', () => {
  it('raises minSdk to the SDK floor', () => {
    expect(patchProjectBuildGradle(PROJECT_BUILD_GRADLE)).toContain('minSdkVersion = 25');
  });

  it('leaves a higher minSdk alone', () => {
    const higher = PROJECT_BUILD_GRADLE.replace('minSdkVersion = 24', 'minSdkVersion = 26');
    expect(patchProjectBuildGradle(higher)).toContain('minSdkVersion = 26');
  });

  it('pins the Kotlin plugin on the classpath, not just ext.kotlinVersion', () => {
    const patched = patchProjectBuildGradle(PROJECT_BUILD_GRADLE);
    // ext alone has no effect: React Native's included Gradle build pins the
    // Kotlin plugin version for the whole project.
    expect(patched).toContain('kotlinVersion = "2.2.0"');
    expect(patched).toContain('classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.2.0")');
  });

  it('replaces an existing pinned Kotlin version', () => {
    const pinned = PROJECT_BUILD_GRADLE.replace(
      'classpath("org.jetbrains.kotlin:kotlin-gradle-plugin")',
      'classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.0.0")',
    );
    const patched = patchProjectBuildGradle(pinned);
    expect(patched).toContain('kotlin-gradle-plugin:2.2.0');
    expect(patched).not.toContain('kotlin-gradle-plugin:2.0.0');
  });

  it('is idempotent across prebuilds', () => {
    const once = patchProjectBuildGradle(PROJECT_BUILD_GRADLE);
    expect(patchProjectBuildGradle(once)).toBe(once);
  });

  describe('Expo template, which has no ext block', () => {
    it('declares the floor before expo-root-project fills in its default', () => {
      const patched = patchProjectBuildGradle(EXPO_BUILD_GRADLE);
      const extIndex = patched.indexOf('minSdkVersion = 25');
      const pluginIndex = patched.indexOf('apply plugin: "expo-root-project"');
      expect(extIndex).toBeGreaterThan(-1);
      expect(extIndex).toBeLessThan(pluginIndex);
    });

    it('pins the Kotlin plugin on the classpath', () => {
      expect(patchProjectBuildGradle(EXPO_BUILD_GRADLE)).toContain(
        'classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.2.0")',
      );
    });

    it('is idempotent across prebuilds', () => {
      const once = patchProjectBuildGradle(EXPO_BUILD_GRADLE);
      expect(patchProjectBuildGradle(once)).toBe(once);
    });
  });
});

describe('Kotlin version only ever rises', () => {
  let warn: jest.SpyInstance;
  beforeEach(() => {
    warn = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  });
  afterEach(() => warn.mockRestore());

  const kotlinWarnings = () =>
    warn.mock.calls.map(args => String(args[0])).filter(message => /Kotlin/.test(message) && !/minSdk/.test(message));

  /** Bare template with both the ext value and the classpath pinned to `version`. */
  const bare = (version: string) =>
    PROJECT_BUILD_GRADLE.replace('kotlinVersion = "2.1.20"', `kotlinVersion = "${version}"`).replace(
      'classpath("org.jetbrains.kotlin:kotlin-gradle-plugin")',
      `classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:${version}")`,
    );

  /** Expo template with the classpath pinned to `version`. */
  const expo = (version: string) =>
    EXPO_BUILD_GRADLE.replace(
      'classpath("org.jetbrains.kotlin:kotlin-gradle-plugin")',
      `classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:${version}")`,
    );

  describe.each([
    ['bare template', bare],
    ['Expo template', expo],
  ])('%s', (_name, template) => {
    it.each(['2.1.20', '2.2.0-RC', '2.0.0', '1.9.24'])('raises %s to 2.2.0', version => {
      const patched = patchProjectBuildGradle(template(version));
      expect(patched).toContain('kotlinVersion = "2.2.0"');
      expect(patched).toContain('classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.2.0")');
      expect(patched).not.toContain(`:${version}"`);
      expect(patched).not.toContain(`"${version}"`);
    });

    it.each(['2.2.0', '2.2.10', '2.3.0', '2.4.20', '2.3.0-Beta1', '3.0.0'])(
      'leaves %s unchanged',
      version => {
        const patched = patchProjectBuildGradle(template(version));
        expect(patched).toContain(`kotlinVersion = "${version}"`);
        expect(patched).toContain(`classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:${version}")`);
        if (version !== '2.2.0') {
          expect(patched).not.toContain('"2.2.0"');
          expect(patched).not.toContain(':2.2.0"');
        }
        expect(kotlinWarnings()).toEqual([]);
        expect(patchProjectBuildGradle(patched)).toBe(patched);
      },
    );

    it('leaves an unparseable version unchanged and warns with the 2.2.0 minimum', () => {
      const patched = patchProjectBuildGradle(template('$kotlin_version'));
      expect(patched).toContain('kotlinVersion = "$kotlin_version"');
      expect(patched).toContain(
        'classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlin_version")',
      );
      expect(patched).not.toContain('2.2.0"');
      const messages = kotlinWarnings();
      expect(messages.length).toBeGreaterThan(0);
      for (const message of messages) {
        expect(message).toContain('$kotlin_version');
        expect(message).toContain('2.2.0');
      }
    });
  });

  it('sets 2.2.0 when the version is unset (version-less classpath, no ext)', () => {
    const patched = patchProjectBuildGradle(EXPO_BUILD_GRADLE);
    expect(patched).toContain('kotlinVersion = "2.2.0"');
    expect(patched).toContain('classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.2.0")');
  });

  it('raises the bare ext value and classpath independently', () => {
    const mixed = PROJECT_BUILD_GRADLE.replace('kotlinVersion = "2.1.20"', 'kotlinVersion = "2.3.0"');
    const patched = patchProjectBuildGradle(mixed);
    expect(patched).toContain('kotlinVersion = "2.3.0"');
    // The version-less classpath is unset, so it gets the floor.
    expect(patched).toContain('classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.2.0")');
  });

  describe('Kotlin declared through expo-build-properties', () => {
    const withBuildProperties = (kotlinVersion?: unknown) => ({
      name: 'app',
      slug: 'app',
      plugins: [
        'expo-dev-client',
        ['expo-build-properties', { android: { kotlinVersion }, ios: {} }],
      ] as (string | [string, unknown])[],
    });

    it('reads android.kotlinVersion from the expo-build-properties entry', () => {
      expect(declaredKotlinVersion(withBuildProperties('2.4.20'))).toBe('2.4.20');
      expect(declaredKotlinVersion(withBuildProperties(undefined))).toBeUndefined();
      expect(declaredKotlinVersion({})).toBeUndefined();
    });

    it.each(['2.3.0', '2.4.20'])('keeps a declared %s instead of pinning 2.2.0 over it', version => {
      const patched = patchProjectBuildGradle(EXPO_BUILD_GRADLE, version);
      expect(patched).toContain(`kotlinVersion = "${version}"`);
      expect(patched).toContain(`classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:${version}")`);
      expect(patched).not.toContain('2.2.0"');
    });

    it('raises a declared 2.1.20 to 2.2.0', () => {
      const patched = patchProjectBuildGradle(EXPO_BUILD_GRADLE, '2.1.20');
      expect(patched).toContain('kotlinVersion = "2.2.0"');
      expect(patched).toContain('classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.2.0")');
    });
  });
});
