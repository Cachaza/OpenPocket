#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/diagnostics
clang -Wall -Wextra -Werror -ISources/PocketUSB/include Sources/PocketUSB/PocketUSB.c Diagnostics/uvc.c \
    -framework IOKit -framework CoreFoundation -o .build/diagnostics/uvc
swiftc -warnings-as-errors Diagnostics/capture.swift -o .build/diagnostics/capture
swiftc -warnings-as-errors Diagnostics/formats.swift -o .build/diagnostics/formats
swiftc -warnings-as-errors Diagnostics/audio.swift -o .build/diagnostics/audio
swiftc -warnings-as-errors Diagnostics/tracking.swift Sources/PocketKit/{CameraTracking,Telemetry}.swift -o .build/diagnostics/tracking
