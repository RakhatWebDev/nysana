import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let beeper = EndTimerBeeper()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Club reminders (flutter_local_notifications): taps and reminders
    // while the app is open come through this delegate.
    UNUserNotificationCenter.current().delegate = self
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = registrar(forPlugin: "NysanaEndTimer") {
      registerEndTimer(registrar.messenger())
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// The end timer (T25, end_timer_signals_io.dart): beeps and a screen that
  /// stays on while it runs. The same channel as Android's MainActivity.
  private func registerEndTimer(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "kz.nysana.live/end_timer", binaryMessenger: messenger)
    channel.setMethodCallHandler { [beeper] call, result in
      switch call.method {
      case "beeps":
        do {
          try beeper.play((call.arguments as? [NSNumber] ?? []).map(\.intValue))
          result(nil)
        } catch {
          result(FlutterError(code: "audio", message: "\(error)", details: nil))
        }
      case "keepScreenOn":
        UIApplication.shared.isIdleTimerDisabled = call.arguments as? Bool ?? false
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// Beeps by on/off lengths in ms (on, off, on, …), made as one short WAV.
private final class EndTimerBeeper {
  private static let rate = 22_050
  private var player: AVAudioPlayer?

  func play(_ pattern: [Int]) throws {
    let session = AVAudioSession.sharedInstance()
    // .playback: heard with the ring switch on silent, like a stopwatch on
    // the line should be. .mixWithOthers: the archer's music goes on.
    try session.setCategory(.playback, options: [.mixWithOthers])
    try session.setActive(true)
    let player = try AVAudioPlayer(data: Self.wav(pattern))
    self.player = player
    player.play()
  }

  /// 16-bit mono PCM; the two tones of Android's TONE_DTMF_A.
  private static func wav(_ pattern: [Int]) -> Data {
    var pcm = Data()
    for (i, ms) in pattern.enumerated() {
      let count = rate * max(ms, 0) / 1000
      for n in 0..<count {
        var v = 0.0
        if i % 2 == 0 {
          let t = Double(n) / Double(rate)
          // A 5 ms fade at both ends: no clicks.
          let fade = min(1, Double(min(n, count - n)) / (Double(rate) * 0.005))
          v = 0.45 * fade * (sin(2 * .pi * 697 * t) + sin(2 * .pi * 1633 * t))
        }
        withUnsafeBytes(of: Int16(v * 32_767).littleEndian) { pcm.append(contentsOf: $0) }
      }
    }
    var out = Data()
    func u32(_ v: Int) {
      withUnsafeBytes(of: UInt32(v).littleEndian) { out.append(contentsOf: $0) }
    }
    func u16(_ v: Int) {
      withUnsafeBytes(of: UInt16(v).littleEndian) { out.append(contentsOf: $0) }
    }
    out.append(contentsOf: "RIFF".utf8)
    u32(36 + pcm.count)
    out.append(contentsOf: "WAVEfmt ".utf8)
    u32(16)
    u16(1)  // PCM
    u16(1)  // mono
    u32(rate)
    u32(rate * 2)
    u16(2)
    u16(16)
    out.append(contentsOf: "data".utf8)
    u32(pcm.count)
    out.append(pcm)
    return out
  }
}
