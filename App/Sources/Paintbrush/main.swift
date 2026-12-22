// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

let app = PaintApplication.shared
// The first document controller to be created becomes the shared one.
let documentController = DocumentController()
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.mainMenu = MainMenu.make()
app.run()
