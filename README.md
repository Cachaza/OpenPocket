# OpenPocket

Control a DJI Osmo Pocket 3 from your Mac. Drag to aim, draw a box to start ActiveTrack and save a shot so you can get back to it with a click.

**[▶ Watch the narrated demo · 1:00](https://cachaza.dev/blog/openpocket/#demo)** · [Install](#install) · [Recording guide](docs/guide.md)

[![Play the OpenPocket walkthrough on cachaza.dev](docs/media/poster.jpg)](https://cachaza.dev/blog/openpocket/#demo)

## Where do you want to record?

| | How to start |
| --- | --- |
| **On the Pocket** | Select **Video**, unplug USB and click **Connect wirelessly**. The Mac shows a 720p preview while the Pocket records to microSD. You can [import the original](docs/guide.md#record-on-the-pocket-over-wi-fi) after the take. |
| **On the Mac** | Connect USB, select **Webcam** and [choose a microphone](docs/guide.md#audio). The default is **Video only**. Press ⌘R to start or stop recording. |

I recorded [20 minutes of 4K with ActiveTrack](docs/studio.md#sustained-test-on-a-pocket-3) on my Pocket 3. Check your sound with a short take first. Wi-Fi shows mic activity but has no headphone playback.

## Install

You'll need macOS 14 or later, a Metal-capable Mac and Xcode. This preview builds locally. There's no notarized download yet.

```sh
git clone https://github.com/Cachaza/OpenPocket.git
cd OpenPocket
./Scripts/build.sh
open dist/OpenPocket.app
```

[Save a shot](docs/wireless-scenes.md) · [Connect an AI client](docs/automation.md) · [See what works](docs/features.md) · [Contribute](CONTRIBUTING.md)

<details>
<summary>Screenshots and demo files</summary>

![Record](docs/images/record.jpg)
![Adjust](docs/images/adjust.jpg)
![Automate](docs/images/automate.jpg)

The [walkthrough](docs/media/OpenPocket-demo.mp4) has [English captions](docs/media/OpenPocket-en.vtt), [“Laundry On The Wire” by Holizna](https://opengameart.org/content/lo-fi-and-chill-collection) (CC0) and an AI voiceover made with the author’s voice clone using [ElevenLabs v4](https://elevenlabs.io/v4). It uses sample readings and a [public-domain photo by Glacier National Park](https://commons.wikimedia.org/wiki/File:Stanton_and_Vaught_Reflection_4_12_16_%2826418334366%29.jpg). [Music-only and silent versions](https://github.com/Cachaza/OpenPocket/releases/tag/v0.2.0) are also available.

</details>

An independent [MIT-licensed](LICENSE) Swift app. No account, backend or subscription. [Privacy](PRIVACY.md)
