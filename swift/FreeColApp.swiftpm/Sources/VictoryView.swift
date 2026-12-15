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
import FreeColMap
import SwiftUI

/// The game won (Java's gameEndedHandler): the high scores, saying
/// whether the score earned a place, and the victory dialog, with its
/// picture, to play on or quit for a new game.  Java shows the two one
/// after the other; here they share a screen.
struct VictoryView: View {
    @Environment(GameStore.self) private var store
    let request: ServerRequest
    let images: MapImageStore
    @State private var scores: [HighScoreRow] = []

    var body: some View {
        if case let .victory(_, highScoreText, text, continuePlaying, quit) = request {
            NavigationStack {
                List {
                    Section {
                        VStack(spacing: 16) {
                            Text(text).font(.largeTitle).bold().multilineTextAlignment(.center)
                            if let picture = images.image(MapImage("image.flavor.Victory")) {
                                Image(uiImage: picture).resizable().scaledToFit().frame(maxHeight: 320)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical)
                    }
                    Section(tr("reportHighScoresAction.name", "High scores")) {
                        Text(highScoreText).font(.headline)
                    }
                    HighScoresList(scores: scores)
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(quit, role: .destructive) { store.answer(request, .accept(false)) }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(continuePlaying) { store.answer(request, .accept(true)) }
                    }
                }
            }
            .interactiveDismissDisabled()
            .task { scores = await store.highScores() }
        }
    }
}
