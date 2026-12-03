import AppKit

struct NotchLayoutMetrics: Equatable {
    let screenFrame: CGRect
    let hasPhysicalNotch: Bool
    let notchWidth: CGFloat
    let notchHeight: CGFloat

    let expandedWidth: CGFloat = 640
    let expandedHeight: CGFloat = 348

    let horizontalShadowPadding: CGFloat = 28
    let bottomShadowPadding: CGFloat = 32

    var windowFrame: CGRect {
        let totalWidth = expandedWidth + (horizontalShadowPadding * 2)
        let totalHeight = expandedHeight + bottomShadowPadding
        let x = round(screenFrame.midX - totalWidth / 2)
        let y = screenFrame.maxY - totalHeight
        return CGRect(x: x, y: y, width: totalWidth, height: totalHeight)
    }

    var triggerRect: CGRect {
        let width = max(notchWidth + 56, 240)
        let belowTop = max(notchHeight + 10, 42)
        let topOverflow: CGFloat = 12
        let x = round(screenFrame.midX - width / 2)
        let y = screenFrame.maxY - belowTop
        return CGRect(x: x, y: y, width: width, height: belowTop + topOverflow)
    }

    var expandedActiveRect: CGRect {
        let grace: CGFloat = 16
        let topOverflow: CGFloat = 12
        let width = expandedWidth + (grace * 2)
        let belowTop = expandedHeight + grace
        let x = round(screenFrame.midX - width / 2)
        let y = screenFrame.maxY - belowTop
        return CGRect(x: x, y: y, width: width, height: belowTop + topOverflow)
    }

    static func forScreen(_ screen: NSScreen) -> NotchLayoutMetrics {
        let frame = screen.frame
        let safeTop = screen.safeAreaInsets.top
        let hasNotch = safeTop > 0
        let height = hasNotch ? safeTop : 30

        var width: CGFloat = 200
        if hasNotch,
           let leftArea = screen.auxiliaryTopLeftArea,
           let rightArea = screen.auxiliaryTopRightArea {
            let computed = frame.width - leftArea.width - rightArea.width
            if computed > 100 && computed < 360 {
                width = computed
            }
        }

        return NotchLayoutMetrics(
            screenFrame: frame,
            hasPhysicalNotch: hasNotch,
            notchWidth: width,
            notchHeight: height
        )
    }

    static func screenContaining(point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.insetBy(dx: -2, dy: -2).contains(point) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }
}
