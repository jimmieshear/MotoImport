#!/bin/bash
# Regenerates Resources/AppIcon.icns from ../image.jpg.
#
# Uses the shared iconforge tool (~/Developer/iconforge). The flags below are the
# recipe for this icon: lift the near-black flat art onto a slate plate and keep
# the camera lens blue.
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v iconforge >/dev/null; then
	echo "iconforge not found -- build it with ~/Developer/iconforge/build.sh" >&2
	exit 1
fi

mkdir -p Resources
iconforge ../image.jpg \
	-o Resources/AppIcon.icns \
	--preview Resources/AppIcon-preview.png \
	--dark '#2C333D:#12151A' \
	--light '#F1F4F8:#C0C9D5' \
	--accent '#3DA9FF'

echo "==> rebuild the app to pick it up: ./build.sh"
