import Foundation
import SkipFuse
import SwiftUI

/* SKIP @bridge */public struct SvyazkaRootView : View {
    @State var model = AppModel()

    /* SKIP @bridge */public init() {
    }

    public var body: some View {
        ContentView(model: model)
            .task { await model.syncLoop() }
    }
}

/* SKIP @bridge */public final class SvyazkaAppDelegate : Sendable {
    /* SKIP @bridge */public static let shared = SvyazkaAppDelegate()

    private init() {
    }

    /* SKIP @bridge */public func onInit() {}
    /* SKIP @bridge */public func onLaunch() {}
    /* SKIP @bridge */public func onResume() {}
    /* SKIP @bridge */public func onPause() {}
    /* SKIP @bridge */public func onStop() {}
    /* SKIP @bridge */public func onDestroy() {}
    /* SKIP @bridge */public func onLowMemory() {}
}
