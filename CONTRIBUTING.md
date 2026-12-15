# Contributing to OpenPocket

Start with the [architecture](docs/architecture.md) and [interoperability notes](docs/interoperability.md). The [control design](docs/control-design.md), [app investigation](docs/pocket-analysis.md) and [hardware logs](docs/evidence) explain how the controls were tested.

Build with `Scripts/build.sh`, run `swift test` and check [hardware test instructions](docs/checklist.md) before exercising physical controls. Report the model and firmware, camera mode, settings before and after the test, and how you confirmed the effect. A command acknowledgement alone does not establish that the camera moved or changed focus.

Please keep changes focused. Put protocol logic and tests in PocketKit, expose supported actions through the app and MCP, and keep camera settings distinct from Mac processing. Use public APIs, compatible licenses and independent implementations. Do not submit proprietary code, LUTs, extracted assets or unredacted packet dumps.

Use a hardware report for compatibility results. Never attach credentials, pairing material, private video, diagnostic paths or serial numbers. For security concerns use GitHub's private vulnerability reporting when available.
