require "json"

package = JSON.parse(File.read(File.join(__dir__, "package.json")))

Pod::Spec.new do |s|
  s.name         = "TrustPinReactNative"
  s.version      = package["version"]
  s.summary      = package["description"]
  s.homepage     = package["homepage"]
  s.license      = { :type => "Commercial", :file => "LICENSE" }
  s.authors      = package["author"]
  s.source       = { :git => "https://github.com/trustpin-cloud/react-native.sdk.git", :tag => "v#{s.version}" }

  # macOS 13 follows when react-native-macos reaches the RN >= 0.85 floor
  # Darwin sources are kept macOS-compatible until then.
  s.platforms    = { :ios => "15.0" }
  s.swift_version = "6.2"

  s.source_files = "ios/**/*.{h,m,mm,swift}"
  # ios/Tests/** are XCTest sources, hosted by the example app's
  # TrustPinExampleTests bundle. They must not compile into the pod library
  # target, which has no XCTest module ("No such module 'XCTest'").
  s.exclude_files = "ios/Tests/**/*"
  # The ObjC(+​+) adapter headers import the codegen spec (C++). Keeping them
  # out of the public umbrella lets Swift's underlying-module import compile
  # the pod's ObjC module as plain ObjC; nothing outside the pod needs these
  # classes — both are registered by module name (codegen provider / RCT).
  s.private_header_files = [
    "ios/TrustPinReactNativeModule.h",
    "ios/TrustPinURLRequestHandler.h",
  ]
  s.pod_target_xcconfig = { "DEFINES_MODULE" => "YES" }

  # Native SDK, locked to the 8.0.x line. TrustPinKit ships as a Swift package
  # (swift.sdk), not a pod: React Native's spm_dependency helper adds the
  # package to the Pods project at `pod install`. @trustpin/react-native-attest
  # names the same package URL and requirement; the helper adds the package
  # once, with the requirement of whichever podspec it sees first.
  unless defined?(spm_dependency)
    raise Pod::Informative, "#{s.name} needs React Native's spm_dependency " \
      "helper (react-native >= 0.85): run `pod install` from a React Native app " \
      "whose Podfile requires react_native_pods.rb."
  end
  spm_dependency(s,
    url: "https://github.com/trustpin-cloud/swift.sdk",
    requirement: { kind: "upToNextMinorVersion", minimumVersion: "8.0.0" },
    products: ["TrustPinKit"]
  )

  # A static pod target links the package's dynamic frameworks but cannot
  # embed them in the app. trustpin_post_install(installer), defined by
  # scripts/trustpin_pods.rb and called from the app's Podfile post_install,
  # adds them to the app target. Loading it here makes the function available
  # to the Podfile without a `require`.
  require File.join(__dir__, "scripts", "trustpin_pods.rb")

  # Without that call the app would build and then crash at launch
  # ("Library not loaded: @rpath/TrustPinKit.framework"). The helper sets
  # TRUSTPIN_APP_EMBEDS_SWIFT_SDK on this pod target; its absence fails the
  # build here instead, with the fix in the message.
  s.script_phase = {
    :name => "[TrustPin] Check that the app embeds TrustPinKit",
    :execution_position => :before_compile,
    :always_out_of_date => "1",
    :script => <<~'SH'
      if [ "${TRUSTPIN_APP_EMBEDS_SWIFT_SDK:-}" != "YES" ]; then
        echo "error: TrustPin: TrustPinKit is not embedded in the app. Add trustpin_post_install(installer) to the post_install block of ios/Podfile, then run pod install. Without it the app fails at launch with \"Library not loaded: @rpath/TrustPinKit.framework\"."
        exit 1
      fi
    SH
  }

  # React Native core + New Architecture (TurboModule codegen) dependencies.
  install_modules_dependencies(s)
end
