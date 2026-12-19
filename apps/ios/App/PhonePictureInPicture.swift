import AVFoundation
import AVKit
import SwiftUI

// Keep AVKit on the same layer that displays the game. No duplicate player,
// source URL, companion lease or change to the tile's audio focus is needed.
struct PhoneVideo: UIViewRepresentable {
  @EnvironmentObject private var picture: PhonePictureInPicture
  @ObservedObject var tile: Tile
  let fullscreen: Bool

  func makeCoordinator() -> PhonePictureInPicture { picture }
  func makeUIView(context: Context) -> Screen { Screen() }

  func updateUIView(_ view: Screen, context: Context) {
    let layer = view.surface
    if layer.player !== tile.player { layer.player = tile.player }
    if fullscreen {
      picture.attach(layer, to: tile)
    } else {
      picture.detach(layer)
    }
  }

  static func dismantleUIView(_ view: Screen, coordinator: PhonePictureInPicture) {
    coordinator.detach(view.surface)
    view.surface.player = nil
  }
}

@MainActor
final class PhonePictureInPicture: NSObject, ObservableObject,
  @MainActor AVPictureInPictureControllerDelegate
{
  #if DEBUG && targetEnvironment(simulator)
    @Published private(set) var testHandoff =
      AVPictureInPictureController.isPictureInPictureSupported()
      ? "PiP pending" : "PiP unsupported"
  #endif
  private weak var tile: Tile?
  private weak var layer: AVPlayerLayer?
  private var controller: AVPictureInPictureController?
  private var starting = false
  private var restoring = false
  private var background = false
  private var timeout: Task<Void, Never>?

  func attach(_ layer: AVPlayerLayer, to tile: Tile) {
    if self.layer !== layer || self.tile !== tile {
      if let old = self.layer { detach(old) }
      guard AVPictureInPictureController.isPictureInPictureSupported(),
        let controller = AVPictureInPictureController(playerLayer: layer)
      else { return }
      self.layer = layer
      self.tile = tile
      self.controller = controller
      controller.delegate = self
    }
    controller?.canStartPictureInPictureAutomaticallyFromInline = tile.playing
  }

  func detach(_ layer: AVPlayerLayer) {
    guard self.layer === layer else { return }
    timeout?.cancel()
    controller?.delegate = nil
    controller?.canStartPictureInPictureAutomaticallyFromInline = false
    if starting || controller?.isPictureInPictureActive == true {
      controller?.stopPictureInPicture()
    }
    starting = false
    restoring = false
    controller = nil
    self.layer = nil
    tile = nil
  }

  private func ownsVideo(_ candidate: Tile) -> Bool {
    candidate === tile && (starting || controller?.isPictureInPictureActive == true)
  }

  func resumeAfterInterruption(_ deck: Deck) {
    for game in deck.tiles where game.playing && (deck.active || ownsVideo(game)) {
      game.player.play()
    }
  }

  func changePhase(to phase: ScenePhase, deck: Deck) {
    deck.active = phase == .active
    background = phase == .background
    timeout?.cancel()
    if deck.active {
      if let controller, controller.isPictureInPictureActive {
        restoring = true
        controller.stopPictureInPicture()
      }
      for game in deck.tiles where game.playing && !deck.interrupted && !ownsVideo(game) {
        game.player.play()
      }
      return
    }

    // AVKit starts PiP during the transition. Pausing at .inactive cancels it.
    for game in deck.tiles {
      if game === tile, game.playing, deck.showPlayer, !deck.usingWebPlayer,
        controller != nil, layer?.isReadyForDisplay == true || ownsVideo(game)
      {
        continue
      }
      game.player.pause()
    }
    guard background, let tile else { return }
    // Automatic PiP can be disabled in Settings. Don't leave audio playing
    // indefinitely when the system declines without a delegate callback.
    timeout = Task { [weak self, weak tile] in
      try? await Task.sleep(for: .seconds(2))
      guard !Task.isCancelled, let self, let tile, self.background,
        self.tile === tile, !self.ownsVideo(tile)
      else { return }
      tile.player.pause()
    }
  }

  func pictureInPictureControllerWillStartPictureInPicture(_ pip: AVPictureInPictureController) {
    guard controller === pip else { return }
    starting = true
  }

  func pictureInPictureControllerDidStartPictureInPicture(_ pip: AVPictureInPictureController) {
    guard controller === pip else { return }
    #if DEBUG && targetEnvironment(simulator)
      testHandoff = "PiP started"
    #endif
    starting = false
    timeout?.cancel()
  }

  func pictureInPictureController(
    _ pip: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error
  ) {
    guard controller === pip else { return }
    starting = false
    if background { tile?.player.pause() }
  }

  func pictureInPictureController(
    _ pip: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler complete:
      @escaping (Bool) -> Void
  ) {
    // The full-screen cover and original player stay mounted during PiP.
    guard controller === pip, let tile, tile.deck.showPlayer else {
      complete(false)
      return
    }
    restoring = true
    complete(true)
  }

  func pictureInPictureControllerDidStopPictureInPicture(_ pip: AVPictureInPictureController) {
    guard controller === pip else { return }
    starting = false
    defer { restoring = false }
    guard let tile, tile.playing, !tile.deck.interrupted else { return }
    // Respect Pause and Close from the system window on returning to the app.
    if (background && !restoring) || tile.player.timeControlStatus == .paused {
      tile.toggle()
    }
  }
}
