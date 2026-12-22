import SceneKit

@MainActor
func checkThumbButtons(_ stage: MouseStage) throws {
    // Cast from the thumb side towards the center, in millimeters.
    SCNTransaction.flush()
    let targets: [(CGFloat, CGFloat, String?)] = [
        (15, 26, "3"), (-4, 24, "5"), (-16, 14, "4"), (-20, 23, nil),
    ]
    for (z, y, expected) in targets {
        let hits = stage.scene!.rootNode.hitTestWithSegment(
            from: SCNVector3(-65, y, z), to: SCNVector3(0, y, z),
            options: [
                SCNHitTestOption.backFaceCulling.rawValue: false,
                SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.all.rawValue,
            ])
        guard let hit = hits.min(by: { $0.worldCoordinates.x < $1.worldCoordinates.x }),
            hit.node.name.flatMap(Int.init) == expected.flatMap(Int.init)
        else {
            let names = hits.map { "\($0.node.name ?? "-") at \($0.worldCoordinates)" }
            throw Failure("Thumb target at z=\(z), y=\(y) expected \(expected ?? "housing"), hit \(names)")
        }
    }
}

@MainActor
func checkMirrorRotation(_ stage: MouseStage) throws {
    guard let orbit = stage.pointOfView?.parent,
        let left = stage.scene?.rootNode.childNode(withName: "0", recursively: true)?.geometry?.firstMaterial
    else { throw Failure("Missing camera orbit or left button.") }
    func drag() throws {
        func event(_ type: NSEvent.EventType, _ x: CGFloat) throws -> NSEvent {
            guard
                let event = NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: x, y: 50), modifierFlags: [], timestamp: 0,
                    windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            else { throw Failure("Could not create a local drag event.") }
            return event
        }
        stage.mouseDown(with: try event(.leftMouseDown, 50))
        stage.mouseDragged(with: try event(.leftMouseDragged, 90))
        stage.mouseUp(with: try event(.leftMouseUp, 90))
    }
    let initial = orbit.eulerAngles.y
    stage.testing = false
    try drag()
    let rotated = orbit.eulerAngles.y
    guard abs(rotated - initial) > 0.1 else { throw Failure("Dragging did not rotate the paused model.") }
    stage.testing = true
    stage.update(0, [0], nil)
    try drag()
    guard abs(orbit.eulerAngles.y - rotated) < 0.001,
        left.emission.contents as? NSColor == NSColor.systemOrange
    else { throw Failure("Live highlights must keep the chosen angle and light the pressed button.") }
    stage.testing = false
    stage.update(0, [], nil)
    guard left.emission.contents as? NSColor != NSColor.systemOrange else {
        throw Failure("The highlight stayed active after stopping.")
    }
}
