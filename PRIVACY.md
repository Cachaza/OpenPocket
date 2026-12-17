# What stays on the Mac

OpenPocket has no account, analytics service or project backend. The Mac talks directly to cameras over USB, Bluetooth and the local network. Joining a camera access point can change the Mac’s active Wi-Fi network.

* Video, imported footage and stills are local files. Import leaves the card original intact. Check Mac disk space before copying long takes. A camera may keep recording if the Mac app closes.
* Saved scenes can include a frame from your camera, device information, camera settings and microphone state. Local preferences and saved scenes survive relaunch. Check thumbnails before sharing a screenshot.
* Camera-side tracking sends a target rectangle to the Pocket. Optional Mac Vision processing runs locally.
* Local MCP is off initially. Enabling it allows programs running as your Mac user to operate the camera, including movement, audio changes and recording. The helper uses standard input and output and the app’s local IPC. Any AI client you connect has its own data policy. Review its settings before sharing camera status or file names. You can turn MCP off in the app.
* **Share preview frames** is a separate, remembered opt-in under Local MCP. While both switches are on, any client running as your Mac user can request live JPEG images with `get_frame`. OpenPocket records the request in Activity and keeps the image in memory only. Your client may retain the image or send it to a remote provider. Turning sharing off blocks future requests.
* Virtual camera output is off at launch. Sharing publishes the processed preview to the selected local camera extension. Other apps using that camera can see it. No audio is included. Remote start requires separate permission for this session. Stopping Local MCP alone leaves an active output running.
* Lens calibration keeps the still in memory and saves only the coefficient under a key derived from the camera, format and zoom.
* Documentation links open external websites. The app does not download conversion LUTs for you.

Review diagnostics before sharing. Omit camera identifiers, network names, pairing details, personal paths and private footage.
