import Carbon
import Foundation

enum HotKeyID: UInt32, CaseIterable {
    case openFinder = 1
    case minimizeFrontWindow = 2
    case toggleDesktop = 3
    case musicPlayPause = 4
    case musicPreviousTrack = 5
    case musicNextTrack = 6
    case openSystemSettings = 7
    case musicVolumeUp = 8
    case musicVolumeDown = 9
    case musicMute = 10
    case radialLauncher = 11

    static let systemCases: [HotKeyID] = [.openFinder, .minimizeFrontWindow, .toggleDesktop]
    static let musicCases: [HotKeyID] = [
        .musicPlayPause,
        .musicPreviousTrack,
        .musicNextTrack,
        .musicVolumeUp,
        .musicVolumeDown,
        .musicMute,
    ]

    var title: String {
        switch self {
        case .openFinder: return "打开访达"
        case .minimizeFrontWindow: return "最小化当前窗口"
        case .toggleDesktop: return "显示桌面"
        case .musicPlayPause: return "播放 / 暂停"
        case .musicPreviousTrack: return "上一曲"
        case .musicNextTrack: return "下一曲"
        case .openSystemSettings: return "打开系统设置"
        case .musicVolumeUp: return "音量增大"
        case .musicVolumeDown: return "音量减小"
        case .musicMute: return "静音 / 取消静音"
        case .radialLauncher: return "打开应用圆盘"
        }
    }

    var defaultKeyCode: UInt32 {
        switch self {
        case .openFinder: return UInt32(kVK_ANSI_E)
        case .minimizeFrontWindow: return UInt32(kVK_Escape)
        case .toggleDesktop: return UInt32(kVK_ANSI_D)
        case .musicPlayPause: return UInt32(kVK_ANSI_G)
        case .musicPreviousTrack: return UInt32(kVK_ANSI_D)
        case .musicNextTrack: return UInt32(kVK_ANSI_F)
        case .openSystemSettings: return UInt32(kVK_ANSI_P)
        case .musicVolumeUp: return UInt32(kVK_UpArrow)
        case .musicVolumeDown: return UInt32(kVK_DownArrow)
        case .musicMute: return UInt32(kVK_ANSI_M)
        case .radialLauncher: return HotKeyConstants.modifierOnlyKeyCode
        }
    }

    var defaultModifiers: UInt32 {
        switch self {
        case .openFinder, .minimizeFrontWindow, .toggleDesktop:
            return UInt32(cmdKey)
        case .musicPlayPause, .musicPreviousTrack, .musicNextTrack,
             .openSystemSettings, .musicVolumeUp, .musicVolumeDown, .musicMute,
             .radialLauncher:
            return UInt32(optionKey)
        }
    }

    var defaultEnabled: Bool {
        switch self {
        case .musicVolumeUp, .musicVolumeDown, .musicMute, .openSystemSettings:
            return false
        default:
            return true
        }
    }
}
