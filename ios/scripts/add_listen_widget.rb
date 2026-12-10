# Adds the ListenWidget (Live Activity) extension target to Runner.xcodeproj.
# Idempotent: re-running leaves an already configured project unchanged.
#
#   GEM_HOME="$(brew --prefix cocoapods)/libexec" \
#     "$(brew --prefix cocoapods)/libexec/bin/../../libexec/bin/ruby" ...
# or simply, with CocoaPods' bundled gems on the path:
#   GEM_HOME=/opt/homebrew/Cellar/cocoapods/<ver>/libexec ruby ios/scripts/add_listen_widget.rb
require 'xcodeproj'

ROOT = File.expand_path('..', __dir__)
project = Xcodeproj::Project.open(File.join(ROOT, 'Runner.xcodeproj'))

TEAM = '37TC2VKVJ6'
EXT_NAME = 'ListenWidget'
EXT_BUNDLE_ID = 'com.walhallaa.kachaowReader.v02.ListenWidget'
EXT_DEPLOYMENT = '16.2'

app = project.targets.find { |t| t.name == 'Runner' } or abort('Runner target missing')

# --- Runner: entitlements (App Group) -------------------------------------
app.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end

runner_group = project.main_group.find_subpath('Runner', false)
%w[Runner.entitlements LiveActivityPlugin.swift].each do |name|
  next if runner_group.files.any? { |f| f.path == name }
  ref = runner_group.new_file(name)
  app.source_build_phase.add_file_reference(ref) if name.end_with?('.swift')
end

# --- Extension target ------------------------------------------------------
ext = project.targets.find { |t| t.name == EXT_NAME }
unless ext
  ext = project.new_target(:app_extension, EXT_NAME, :ios, EXT_DEPLOYMENT, nil, :swift)
end

group = project.main_group.find_subpath(EXT_NAME, false) ||
        project.main_group.new_group(EXT_NAME, EXT_NAME)

def ensure_file(group, name)
  group.files.find { |f| f.path == name } || group.new_file(name)
end

shared = ensure_file(group, 'ListenActivityShared.swift')
views = ensure_file(group, 'ListenLiveActivity.swift')
bundle = ensure_file(group, 'ListenWidgetBundle.swift')
ensure_file(group, 'Info.plist')
ensure_file(group, 'ListenWidget.entitlements')
xcconfig = ensure_file(group, 'ListenWidget.xcconfig')

[shared, views, bundle].each do |ref|
  unless ext.source_build_phase.files_references.include?(ref)
    ext.source_build_phase.add_file_reference(ref)
  end
end
# The intents + attributes also compile into the app (intents run there).
unless app.source_build_phase.files_references.include?(shared)
  app.source_build_phase.add_file_reference(shared)
end

%w[SwiftUI WidgetKit ActivityKit AppIntents].each do |fw|
  ref = project.frameworks_group.files.find { |f| f.path == "System/Library/Frameworks/#{fw}.framework" }
  ref ||= project.frameworks_group.new_file("System/Library/Frameworks/#{fw}.framework", :sdk_root)
  unless ext.frameworks_build_phase.files_references.include?(ref)
    ext.frameworks_build_phase.add_file_reference(ref)
  end
end

# Same configuration names as the app (Debug / Release / Profile).
app.build_configurations.each do |app_config|
  config = ext.build_configurations.find { |c| c.name == app_config.name } ||
           ext.add_build_configuration(app_config.name, app_config.type)
  config.base_configuration_reference = xcconfig
  s = config.build_settings
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = EXT_BUNDLE_ID
  s['INFOPLIST_FILE'] = "#{EXT_NAME}/Info.plist"
  s['CODE_SIGN_ENTITLEMENTS'] = "#{EXT_NAME}/ListenWidget.entitlements"
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['DEVELOPMENT_TEAM'] = TEAM
  s['IPHONEOS_DEPLOYMENT_TARGET'] = EXT_DEPLOYMENT
  s['SWIFT_VERSION'] = '5.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['SKIP_INSTALL'] = 'YES'
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['MARKETING_VERSION'] = '$(FLUTTER_BUILD_NAME)'
  s['CURRENT_PROJECT_VERSION'] = '$(FLUTTER_BUILD_NUMBER)'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
  s['SWIFT_EMIT_LOC_STRINGS'] = 'YES'
  s['ENABLE_BITCODE'] = 'NO'
  s['SDKROOT'] = 'iphoneos'
  s['SUPPORTED_PLATFORMS'] = 'iphoneos iphonesimulator'
  s['SWIFT_OPTIMIZATION_LEVEL'] = app_config.name == 'Debug' ? '-Onone' : '-O'
  s.delete('ASSETCATALOG_COMPILER_APPICON_NAME')
end

# --- Embed the extension in the app ---------------------------------------
app.add_dependency(ext) unless app.dependencies.any? { |d| d.target == ext }

embed = app.copy_files_build_phases.find { |p| p.name == 'Embed Foundation Extensions' }
unless embed
  embed = project.new(Xcodeproj::Project::Object::PBXCopyFilesBuildPhase)
  embed.name = 'Embed Foundation Extensions'
  embed.symbol_dst_subfolder_spec = :plug_ins
  embed.dst_path = ''
  # Before Flutter's "Thin Binary" / run-script phases: embedding after them
  # creates the well-known "Cycle inside Runner" build error.
  index = app.build_phases.index { |p| p.is_a?(Xcodeproj::Project::Object::PBXShellScriptBuildPhase) && p.name == 'Thin Binary' } ||
          app.build_phases.length
  app.build_phases.insert(index, embed)
end
unless embed.files_references.include?(ext.product_reference)
  build_file = embed.add_file_reference(ext.product_reference)
  build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
end

# Automatic signing for the new target (TargetAttributes).
attrs = project.root_object.attributes['TargetAttributes'] ||= {}
attrs[ext.uuid] ||= {}
attrs[ext.uuid]['CreatedOnToolsVersion'] ||= '16.0'
attrs[ext.uuid]['DevelopmentTeam'] = TEAM
attrs[ext.uuid]['ProvisioningStyle'] = 'Automatic'

project.save
puts "ListenWidget target ready (#{ext.uuid})"
