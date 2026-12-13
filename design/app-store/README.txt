PumpTally App Store media
English (U.S.)
Header and search artwork · v1.8 (build 18) · December 12, 2026
Gallery screenshots and videos · v1.7 (build 17) · December 9, 2026

The gallery leads with fuel costs, quick logging, and MPG trends, then shows
fill-up history, multiple vehicles, and the receipt after saving. The app
screens show fictional records from isolated Simulator stores.

Generate the upload files

On macOS with Xcode and Python 3.10 or later, set up the video encoder once
from the repository root. The Python package includes FFmpeg.

  python3 -m venv build/app-store-media
  build/app-store-media/bin/python -m pip install imageio-ffmpeg==0.8.2

Run this command to rebuild all 43 exports from the saved sources.

  build/app-store-media/bin/python design/app-store/generate.py

Git tracks the illustrations, Simulator originals, timing files and scripts.
The generator reads the bundled app icon and writes the uploads to Header
and Search Results and App Previews and Screenshots. Git ignores both output
folders and the three review JPEGs in this directory.

Header and Search Results

  Header          Product-Page-Header-3840x1646.png
  Search Results  Search-Results-3840x2560.png

Header and Search Preview.jpg shows the two central safe areas side by side.
At full size the header safe area is 1646 × 661 at (1097, 493). The search
safe area is 2168 × 1030 at (836, 765). Coordinates start at the top left.
Use the Device Preview in App Store Connect to check both placements.
Creative assets display on iOS 27 and later. Approved artwork can be placed
on the live version through the Header and Search Results tab.

App Previews and Screenshots

In Media Manager, upload the matching gallery in filename order.
Each folder contains six opaque portrait PNGs.

  Display class                Simulator                   Portrait pixels
  Dynamic Island (large)       iPhone 17 Pro Max           1320 × 2868
  Dynamic Island (medium)      iPhone 17 Pro               1206 × 2622
  Face ID (large)              iPhone 14 Plus              1284 × 2778
  Face ID (medium)             iPhone 17e                  1170 × 2532
  Home Button (medium)         iPhone SE (3rd generation)   750 × 1334
  iPhone Duo outer             iPhone Duo                  1398 × 2034

Use one accepted resolution for each display class. App Store Connect can scale
the gallery into smaller slots. PumpTally targets iPhone on iOS 17 or later.
The iPad slots and older Home Button classes without an iOS 17 device are
outside that scope.

The Duo inner display still needs a native 2007 × 2853 capture. Device Hub
access was not approved and its inner display returned a black frame through
the CLI. Verify both displays before assigning the Duo gallery. Apple lists
April 2027 as the start of its Duo screenshot requirement for submissions
using the iOS 27.1 SDK or later.

  Face ID and Dynamic Island     PumpTally-App-Preview-886x1920.mp4
  Home Button (medium)           PumpTally-App-Preview-750x1334.mp4

Both exports use actual app footage with English captions and a silent stereo
track. Choose the opening dashboard from about 0:01.25 for the poster frame.
Set it in Media Manager before submitting the preview. App previews appear
ahead of the screenshots in the main gallery.

Simulator Originals contains the native stills for each display class. The
iPhone 17 Pro Max and SE folders also contain source-preview.mov and
video-markers.json. The markers are in seconds from the start of each
recording and determine the opening trim and the caption changes.
Gallery Preview.jpg and First Three Screenshots.jpg are review images.

Artwork source

The two illustrated scenes follow the same stop at the pump. ImageGen
created the gouache-style paintings in Artwork Source. At the Fuel Door.png
shows the fill-up in progress. Back at the Pump.png shows the nozzle returned
to its holster and uses the first painting as its style reference.

Both placements use a single sample entry of 10.00 gallons over 300 miles.
The search image includes a continuous crop of the real Fuel Efficiency and
Cost per Mile cards from PumpTally's saved fill-up screen. The native source
is Simulator Originals/01-iPhone-Dynamic-Island-Large/saved-fill-up-v1.8.png,
captured on iPhone 17 Pro Max using the in-memory UI test fixture.

To regenerate just the header, search image and their shared preview, run
this command from the repository root.

  swift "design/app-store/Artwork Source/RenderPlacements.swift"
