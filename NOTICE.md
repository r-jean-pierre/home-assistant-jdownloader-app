# Third-party notices

This repository contains an independent Home Assistant wrapper and installation metadata for JDownloader 2.

## Home Assistant wrapper

The wrapper is copyright (c) 2026 r-jean-pierre and is licensed under the MIT License in [LICENSE](LICENSE). The same license text is included with the packaged image at `/usr/share/licenses/home-assistant-jdownloader/LICENSE`. This license applies to the wrapper, not automatically to the complete image or its third-party components.

## Upstream container projects

- [jlesage/docker-jdownloader-2 v26.12.2](https://github.com/jlesage/docker-jdownloader-2/tree/v26.12.2), copyright (c) 2026 Jocelyn Le Sage, provides the upstream container and initialization scripts. Its [MIT license](https://github.com/jlesage/docker-jdownloader-2/blob/v26.12.2/LICENSE) is included at `/usr/share/licenses/home-assistant-jdownloader/LICENSE.jlesage-jdownloader`. This wrapper changes the default download paths and output ownership target, adds an Ingress Nginx include, and adds Home Assistant startup scripts.
- [jlesage/docker-baseimage-gui v4.15.4](https://github.com/jlesage/docker-baseimage-gui/tree/v4.15.4), copyright (c) 2024 Jocelyn Le Sage, supplies the GUI base image. Its [MIT license](https://github.com/jlesage/docker-baseimage-gui/blob/v4.15.4/LICENSE) is included at `/usr/share/licenses/home-assistant-jdownloader/LICENSE.jlesage-baseimage-gui`. The image also contains upstream packages and components with their own licenses and notices; this file is not a package-by-package inventory.

The corresponding license texts and this notice are installed under `/usr/share/licenses/home-assistant-jdownloader/` in the packaged image.

## JDownloader 2

JDownloader 2 is developed by AppWork GmbH. The project describes JDownloader as open-source software under the GPL and publishes [GPLv3](https://jdownloader.org/gpl). The upstream Dockerfile obtains `JDownloader.jar` from the official [installer endpoint](https://installer.jdownloader.org/JDownloader.jar). The official [developer guide](https://support.jdownloader.org/en/knowledgebase/article/setup-ide-eclipse) documents source checkouts from the JDownloader SVN repositories.

These references do not establish the source revision or checksum corresponding to the JAR in the pinned container, or the complete licensing and redistribution terms for that binary and its bundled or separately updated plugins. Confirm applicable notices, corresponding-source availability and redistribution rights for the exact contents before distributing the derived image.

## Other services and assets

- [MyJDownloader](https://my.jdownloader.org/) is an optional external service from JDownloader. The App delegates remote account and service access to JDownloader.
- [Home Assistant](https://www.home-assistant.io/) supplies the Supervisor, App Store and Ingress.
- The documentation screenshot was captured by the maintainer on their own Home Assistant installation. The App icons and logos are sourced from the [JDownloader website](https://jdownloader.org/). Their individual asset licenses and any permission for reuse are not asserted here; the names and marks remain with their respective owners.

This App is independent and is not affiliated with JDownloader, AppWork GmbH, jlesage or Home Assistant.
