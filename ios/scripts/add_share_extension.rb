# Adds the ShareExtension target ("Share → Ka-Chaow" for web links from
# Safari, Chrome…) to Runner.xcodeproj, plus the Runner sources that came
# with highlights export. Idempotent: re-running leaves an already
# configured project unchanged — after a merge conflict in project.pbxproj,
# take either side and run this again.
#
#   GEM_HOME=/opt/homebrew/Cellar/cocoapods/<ver>/libexec ruby ios/scripts/add_share_extension.rb
require 'xcodeproj'

ROOT = File.expand_path('..', __dir__)
project = Xcodeproj::Project.open(File.join(ROOT, 'Runner.xcodeproj'))

TEAM = '37TC2VKVJ6'
EXT_NAME = 'ShareExtension'
EXT_BUNDLE_ID = 'com.walhallaa.kachaowReader.v02.ShareExtension'
EXT_DEPLOYMENT = '15.0'

app = project.targets.find { |t| t.name == 'Runner' } or abort('Runner target missing')

# --- Runner sources added alongside ----------------------------------------
runner_group = project.main_group.find_subpath('Runner', false)
%w[ExportFolderPlugin.swift].each do |name|
  next unless File.exist?(File.join(ROOT, 'Runner', name))
  ref = runner_group.files.find { |f| f.path == name } || runner_group.new_file(name)
  unless app.source_build_phase.files_references.include?(ref)
    app.source_build_phase.add_file_reference(ref)
  end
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

controller = ensure_file(group, 'ShareViewController.swift')
ensure_file(group, 'Info.plist')
ensure_file(group, 'ShareExtension.entitlements')
xcconfig = ensure_file(group, 'ShareExtension.xcconfig')

unless ext.source_build_phase.files_references.include?(controller)
  ext.source_build_phase.add_file_reference(controller)
end

%w[UIKit UniformTypeIdentifiers].each do |fw|
  ref = project.frameworks_group.files.find { |f| f.path == "System/Library/Frameworks/#{fw}.framework" }
  ref ||= project.frameworks_group.new_file("System/Library/Frameworks/#{fw}.framework", :sdk_root)
  unless ext.frameworks_build_phase.files_references.include?(ref)
    ext.frameworks_build_phase.add_file_reference(ref)
  end
end

app.build_configurations.each do |app_config|
  config = ext.build_configurations.find { |c| c.name == app_config.name } ||
           ext.add_build_configuration(app_config.name, app_config.type)
  config.base_configuration_reference = xcconfig
  s = config.build_settings
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = EXT_BUNDLE_ID
  s['INFOPLIST_FILE'] = "#{EXT_NAME}/Info.plist"
  s['CODE_SIGN_ENTITLEMENTS'] = "#{EXT_NAME}/ShareExtension.entitlements"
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
  s['ENABLE_BITCODE'] = 'NO'
  s['SDKROOT'] = 'iphoneos'
  s['SUPPORTED_PLATFORMS'] = 'iphoneos iphonesimulator'
  s['SWIFT_OPTIMIZATION_LEVEL'] = app_config.name == 'Debug' ? '-Onone' : '-O'
  s.delete('ASSETCATALOG_COMPILER_APPICON_NAME')
end

# --- Embed the extension in the app ---------------------------------------
app.add_dependency(ext) unless app.dependencies.any? { |d| d.target == ext }

embed = app.copy_files_build_phases.find { |p| p.name == 'Embed Foundation Extensions' }
abort('Embed Foundation Extensions phase missing (run add_listen_widget.rb first)') unless embed
unless embed.files_references.include?(ext.product_reference)
  build_file = embed.add_file_reference(ext.product_reference)
  build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
end

attrs = project.root_object.attributes['TargetAttributes'] ||= {}
attrs[ext.uuid] ||= {}
attrs[ext.uuid]['CreatedOnToolsVersion'] ||= '16.0'
attrs[ext.uuid]['DevelopmentTeam'] = TEAM
attrs[ext.uuid]['ProvisioningStyle'] = 'Automatic'

project.save
puts "ShareExtension target ready (#{ext.uuid})"
