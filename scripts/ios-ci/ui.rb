# Add the test target only to the disposable macOS checkout.
require 'xcodeproj'
path = '.arkui-x/ios/app.xcodeproj'
project = Xcodeproj::Project.open(path)
app = project.targets.find { |t| t.name == 'app' }
tests = project.new_target(:ui_test_bundle, 'CloudUITests', :ios, '17.0')
tests.add_dependency(app)
tests.source_build_phase.add_file_reference(project.main_group.new_file('../../scripts/ios-ci/CloudUITests.swift'))
tests.build_configurations.each do |config|
  config.build_settings.merge!({
    'PRODUCT_NAME' => 'CloudUITests', 'PRODUCT_MODULE_NAME' => 'CloudUITests',
    'SWIFT_VERSION' => '5.0', 'TEST_TARGET_NAME' => 'app',
    'PRODUCT_BUNDLE_IDENTIFIER' => 'com.hdukk.studyhelper.CloudUITests',
    'GENERATE_INFOPLIST_FILE' => 'YES', 'TARGETED_DEVICE_FAMILY' => '1,2'
  })
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.add_build_target(tests, false)
scheme.set_launch_target(app)
scheme.add_test_target(tests)
scheme.save_as(path, 'CloudUITests', true)
