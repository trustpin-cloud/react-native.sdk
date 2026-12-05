# TrustPin CocoaPods helper for React Native apps.
#
# TrustPinKit and TrustPinAttestKit are dynamic xcframeworks distributed as the
# swift.sdk Swift package; CocoaPods trunk does not carry them. The podspecs
# attach the package to the TrustPin pod targets through React Native's
# spm_dependency helper, which is enough to compile, but a static pod target
# does not embed a dynamic framework: without this helper the app builds and
# then fails at launch with "Library not loaded: @rpath/TrustPinKit.framework".
#
# Call it from the app's Podfile:
#
#   post_install do |installer|
#     react_native_post_install(installer, ...)
#     trustpin_post_install(installer)
#   end
#
# It needs no `require`: TrustPinReactNative.podspec loads this file when
# CocoaPods reads it, before post_install runs. It adds the swift.sdk package
# and the products the app uses to every application target of the user
# project, so Xcode links and embeds (Embed & Sign) the frameworks, and marks
# the TrustPinReactNative pod target so its build-time check passes. Running
# `pod install` again adds nothing twice.

module TrustPinPods
  # Must match the spm_dependency calls in both podspecs, and the Package.swift
  # files (scripts/check-version-lockstep.sh asserts it).
  SWIFT_SDK_URL = "https://github.com/trustpin-cloud/swift.sdk"
  SWIFT_SDK_REQUIREMENT = { kind: "upToNextMinorVersion", minimumVersion: "8.0.0" }

  # Build setting the podspec's script phase reads. Its absence fails the
  # build with an actionable error instead of a launch crash.
  EMBED_MARKER = "TRUSTPIN_APP_EMBEDS_SWIFT_SDK"

  PINNING_POD = "TrustPinReactNative"
  ATTEST_POD = "TrustPinReactNativeAttest"
  APPLICATION = "com.apple.product-type.application"

  module_function

  def post_install(installer)
    changed_projects = []

    installer.aggregate_targets.each do |aggregate|
      pod_names = aggregate.pod_targets.map(&:name)
      next unless pod_names.include?(PINNING_POD)

      products = ["TrustPinKit"]
      products << "TrustPinAttestKit" if pod_names.include?(ATTEST_POD)

      project = aggregate.user_project
      next if project.nil?

      aggregate.user_targets.each do |target|
        next unless target.product_type == APPLICATION

        if embed(project, target, products)
          changed_projects << project unless changed_projects.include?(project)
        end
      end
    end

    changed_projects.each(&:save)
    mark_pod_targets(installer)
  end

  # Adds the package (once per project) and each product (once per target).
  # Returns whether the project changed.
  def embed(project, target, products)
    changed = false
    remote = Xcodeproj::Project::Object::XCRemoteSwiftPackageReference
    package = project.root_object.package_references.find do |ref|
      ref.is_a?(remote) && ref.repositoryURL.to_s.sub(/\.git\z/, "").sub(%r{/\z}, "") == SWIFT_SDK_URL
    end
    requirement = SWIFT_SDK_REQUIREMENT.transform_keys(&:to_s)
    if package.nil?
      package = project.new(remote)
      package.repositoryURL = SWIFT_SDK_URL
      package.requirement = requirement
      project.root_object.package_references << package
      changed = true
    elsif package.requirement != requirement
      package.requirement = requirement
      changed = true
    end

    products.each do |name|
      dependency = target.package_product_dependencies.find do |dep|
        dep.product_name == name && dep.package == package
      end
      if dependency.nil?
        dependency = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
        dependency.package = package
        dependency.product_name = name
        target.package_product_dependencies << dependency
        changed = true
      end

      linked = target.frameworks_build_phase.files.any? { |file| file.product_ref == dependency }
      next if linked

      # A linked package product in an application target is embedded and
      # signed by Xcode.
      build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
      build_file.product_ref = dependency
      target.frameworks_build_phase.files << build_file
      changed = true
    end

    if changed
      ::Pod::UI.puts "[TrustPin] #{target.name}: links and embeds #{products.join(', ')} from #{SWIFT_SDK_URL}"
    end
    changed
  end

  def mark_pod_targets(installer)
    projects = installer.respond_to?(:generated_projects) ? installer.generated_projects : [installer.pods_project]
    projects = [installer.pods_project] if projects.nil? || projects.empty?
    projects.compact.each do |project|
      project.targets.each do |target|
        next unless [PINNING_POD, ATTEST_POD].include?(target.name)

        target.build_configurations.each do |config|
          config.build_settings[EMBED_MARKER] = "YES"
        end
      end
    end
  end
end

def trustpin_post_install(installer)
  TrustPinPods.post_install(installer)
end
