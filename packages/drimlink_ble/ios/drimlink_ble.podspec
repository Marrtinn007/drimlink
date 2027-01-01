Pod::Spec.new do |s|
  s.name             = 'drimlink_ble'
  s.version          = '0.1.0'
  s.summary          = 'Native CoreBluetooth Dual-Role BLE transport for DrimLink.'
  s.description      = <<-DESC
Native CoreBluetooth Central and Peripheral GATT Server transport for DrimLink offline encrypted mesh chat.
                       DESC
  s.homepage         = 'https://drimlink.app'
  s.license          = { :type => 'MIT' }
  s.author           = { 'DrimLink' => 'dev@drimlink.app' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '14.0'
  s.frameworks       = 'CoreBluetooth', 'UserNotifications', 'Intents', 'Photos', 'UIKit', 'CoreImage', 'MultipeerConnectivity', 'AVFoundation'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version    = '5.0'
end
