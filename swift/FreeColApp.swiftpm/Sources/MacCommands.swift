//
//  Copyright (C) 2002-2022   The FreeCol Team
//
//  This file is part of FreeCol.
//
//  FreeCol is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 2 of the License, or
//  (at your option) any later version.
//
//  FreeCol is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with FreeCol.  If not, see <http://www.gnu.org/licenses/>.
//

import FreeColEngine
import SwiftUI
import UIKit

/// The game's commands in the menu bar (on the Mac) and for a hardware
/// keyboard (on an iPad), with the keys of Java's client
/// (FreeColMessages.properties, "*Action.accelerator").  Java's Ctrl is
/// Command here, End Turn is Command-Return rather than Return, and the
/// numeric keypad's moves are left to the arrows, Home, End, Page Up and
/// Page Down, its other keys.
struct GameCommands: Commands {
    let store: GameStore

    var body: some Commands {
        // Java's New starts a new game, not another window onto this one.
        CommandGroup(replacing: .newItem) {
            Button(tr("newAction.name", "New Game") + "…") { store.stopGamePrompt = true }
                .keyboardShortcut("n")
                .disabled(!store.hasGame || store.busy)
        }
        CommandGroup(after: .saveItem) {
            Button(tr("saveAction.name", "Save Game") + "…") { store.savePrompt = true }
                .keyboardShortcut("s")
                .disabled(!store.hasGame)
        }
        // Java's keys: + and - typed.
        CommandMenu(tr("menuBar.view", "Map")) {
            Button(tr("zoomInAction.name", "Zoom In")) { store.zoomIn() }
                .keyboardShortcut("+", modifiers: [])
                .disabled(!store.hasGame || !store.canZoomIn)
            Button(tr("zoomOutAction.name", "Zoom Out")) { store.zoomOut() }
                .keyboardShortcut("-", modifiers: [])
                .disabled(!store.hasGame || !store.canZoomOut)
            Button("Actual Size") { store.mapZoom = MapZoom.initial }
                .keyboardShortcut("0", modifiers: [])
                .disabled(!store.hasGame)
        }
        CommandMenu(tr("menuBar.game", "Game")) {
            // Java's key is Return alone, too easily pressed by accident.
            play(tr("endTurnAction.name", "End Turn"), .endTurn, key: .return, modifiers: .command)
            play(tr("waitAction.name", "Wait"), .wait, key: "w")
            Button(tr("executeGotoOrdersAction.name", "Execute Go-to Orders")) { Task { await store.play(.executeGotoOrders) } }
                .keyboardShortcut("o", modifiers: [])
                .disabled(!store.hasGame || store.busy)
            Divider()
            Button(tr("europeAction.name", "Europe")) { Task { await store.openEurope() } }
                .keyboardShortcut("e", modifiers: [])
                .disabled(store.snapshot?.europe == nil || store.busy)
            Button(tr("tradeRouteAction.name", "Trade Routes")) { Task { await store.openRoutes() } }
                .keyboardShortcut("t", modifiers: [])
                .disabled(!store.hasGame || store.busy)
            Divider()
            Button("Sound…") { store.soundSettingsShown = true }
            Divider()
            Button(tr("retireAction.name", "Retire") + "…") { store.retirePrompt = true }
                .disabled(!store.hasGame || store.busy)
        }
        // Java's keys: the function keys, some with Shift.
        CommandMenu(tr("menuBar.report", "Reports")) {
            ForEach(Array(ReportsView.titles.enumerated()), id: \.offset) { i, title in
                let button = Button(title) { Task { await store.openReports(at: i) } }
                    .disabled(!store.hasGame || store.busy)
                if let key = ReportsView.keys[i] {
                    button.keyboardShortcut(Self.functionKey(key.function), modifiers: key.shift ? .shift : [])
                } else {
                    button
                }
            }
        }
        CommandMenu(tr("menuBar.orders", "Unit")) {
            unit(tr("skipUnitAction.name", "Done"), key: " ") { .skip(unitId: $0) }
            unit(tr("sentryAction.name", "Sentry"), key: "s") { .changeState(unitId: $0, state: "SENTRY") }
            unit(tr("fortifyAction.name", "Fortify"), key: "f", enabled: store.actions?.fortify == true) {
                .changeState(unitId: $0, state: "FORTIFYING")
            }
            unit(tr("buildColonyAction.name", "Build Colony"), key: "b", enabled: store.actions?.buildColony == true) { .buildColony(unitId: $0) }
            unit(tr("plowAction.name", "Plow"), key: "p", enabled: store.actions?.improvements["plow"] == true) {
                .improve(unitId: $0, improvementTypeId: "model.improvement.plow")
            }
            unit(tr("roadAction.name", "Road"), key: "r", enabled: store.actions?.improvements["road"] == true) {
                .improve(unitId: $0, improvementTypeId: "model.improvement.road")
            }
            unit(tr("clearForestAction.name", "Clear Forest"), key: "c", enabled: store.actions?.improvements["clearForest"] == true) {
                .improve(unitId: $0, improvementTypeId: "model.improvement.clearForest")
            }
            Button(tr("gotoAction.name", "Go To") + "…") { store.startGoto() }
                .keyboardShortcut("g", modifiers: [])
                .disabled(store.activeUnitId == nil || store.actions?.gotoTile != true || store.busy)
            unit(tr("clearOrdersAction.name", "Clear Orders"), key: "z") { .clearOrders(unitId: $0) }
            unit(tr("disbandUnitAction.name", "Disband"), key: "d") { .disband(unitId: $0) }
            Divider()
            move(tr("moveAction.N.name", "Move North"), "N", .upArrow)
            move(tr("moveAction.NE.name", "Move North-East"), "NE", .pageUp)
            move(tr("moveAction.E.name", "Move East"), "E", .rightArrow)
            move(tr("moveAction.SE.name", "Move South-East"), "SE", .pageDown)
            move(tr("moveAction.S.name", "Move South"), "S", .downArrow)
            move(tr("moveAction.SW.name", "Move South-West"), "SW", .end)
            move(tr("moveAction.W.name", "Move West"), "W", .leftArrow)
            move(tr("moveAction.NW.name", "Move North-West"), "NW", .home)
        }
    }

    /// F1 to F12, as the key equivalents AppKit and UIKit use.
    static func functionKey(_ n: Int) -> KeyEquivalent {
        KeyEquivalent(Character(UnicodeScalar(0xF703 + n)!))
    }

    private func play(_ title: String, _ action: GameEngine.PlayAction, key: KeyEquivalent,
                      modifiers: EventModifiers = []) -> some View {
        Button(title) { Task { await store.play(action) } }
            .keyboardShortcut(key, modifiers: modifiers)
            .disabled(!store.hasGame || store.busy)
    }

    private func unit(_ title: String, key: KeyEquivalent, enabled: Bool = true,
                      _ action: @escaping (String) -> GameEngine.PlayAction) -> some View {
        Button(title) {
            if let id = store.activeUnitId { Task { await store.play(action(id)) } }
        }
        .keyboardShortcut(key, modifiers: [])
        .disabled(store.activeUnitId == nil || !enabled || store.busy)
    }

    private func move(_ title: String, _ direction: String, _ key: KeyEquivalent) -> some View {
        unit(title, key: key) { .move(unitId: $0, direction: direction) }
    }
}

/// A right click (or a two-finger click on a trackpad) where this view
/// lies, for the tile menu that a long press opens on a touch screen.
/// Catalyst gives a right click to a context menu interaction, not as a
/// touch: one on the window asks for a menu, and this answers with none,
/// passing on where the click was.  Clicks on a sheet over this view do
/// not count.  On a touch screen the long press does it, so this is for
/// the Mac only.
struct SecondaryClickReader: UIViewRepresentable {
    var action: (CGPoint) -> Void

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.action = action
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.action = action
    }

    final class Probe: UIView, UIContextMenuInteractionDelegate {
        var action: (CGPoint) -> Void = { _ in }
        private var interaction: UIContextMenuInteraction?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            #if targetEnvironment(macCatalyst)
            if let interaction { interaction.view?.removeInteraction(interaction) }
            interaction = nil
            guard let window else { return }
            let i = UIContextMenuInteraction(delegate: self)
            window.addInteraction(i)
            interaction = i
            #endif
        }

        func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                    configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
            guard let window, let hit = window.hitTest(location, with: nil),
                  Self.screen(of: hit) === Self.screen(of: self) else { return nil }
            let point = window.convert(location, to: self)
            if bounds.contains(point) { action(point) }
            return nil
        }

        /// The SwiftUI screen a view is drawn in: the window's, or a
        /// sheet's.
        private static func screen(of view: UIView) -> UIView? {
            var v: UIView? = view
            while let u = v, !String(describing: type(of: u)).hasPrefix("_UIHostingView") { v = u.superview }
            return v
        }
    }
}

/// Keeps the Mac's window large enough for the map and its panels.
struct MinimumWindowSize: UIViewRepresentable {
    let size: CGSize

    func makeUIView(context: Context) -> UIView {
        let view = SizedView()
        view.size = size
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}

    private final class SizedView: UIView {
        var size = CGSize.zero
        override func didMoveToWindow() {
            super.didMoveToWindow()
            window?.windowScene?.sizeRestrictions?.minimumSize = size
        }
    }
}

/// The scroll wheel and two-finger trackpad scrolling, as pan deltas in
/// points (a Mac, or an iPad with a mouse or trackpad).  A pan recognizer
/// on the window that takes scrolling only, never touches, so dragging
/// and pinching the map are left alone; reported only over this view's
/// screen and bounds, as the right click is.
struct ScrollPanReader: UIViewRepresentable {
    var action: (CGSize) -> Void

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.action = action
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.action = action
    }

    final class Probe: UIView, UIGestureRecognizerDelegate {
        var action: (CGSize) -> Void = { _ in }
        private var pan: UIPanGestureRecognizer?
        private var last: CGPoint = .zero
        private var inside = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let pan { pan.view?.removeGestureRecognizer(pan) }
            pan = nil
            guard let window else { return }
            let p = UIPanGestureRecognizer(target: self, action: #selector(scrolled(_:)))
            p.allowedScrollTypesMask = .all
            p.allowedTouchTypes = []
            p.cancelsTouchesInView = false
            p.delegate = self
            window.addGestureRecognizer(p)
            pan = p
        }

        @objc private func scrolled(_ p: UIPanGestureRecognizer) {
            guard let window else { return }
            let t = p.translation(in: window)
            switch p.state {
            case .began:
                last = .zero
                let location = p.location(in: window)
                let hit = window.hitTest(location, with: nil)
                inside = hit.map { Self.screen(of: $0) === Self.screen(of: self) } ?? false
                    && bounds.contains(window.convert(location, to: self))
                fallthrough
            case .changed:
                if inside { action(CGSize(width: t.x - last.x, height: t.y - last.y)) }
                last = t
            default:
                inside = false
            }
        }

        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        /// The SwiftUI screen a view is drawn in: the window's, or a
        /// sheet's.
        private static func screen(of view: UIView) -> UIView? {
            var v: UIView? = view
            while let u = v, !String(describing: type(of: u)).hasPrefix("_UIHostingView") { v = u.superview }
            return v
        }
    }
}
