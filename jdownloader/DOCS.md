# JDownloader 2

Start the App and select **Open Web UI**. Home Assistant authenticates the browser session and forwards it through Ingress. Show the App in the sidebar for direct access.

![JDownloader 2 desktop in Home Assistant through Ingress](https://raw.githubusercontent.com/r-jean-pierre/home-assistant-jdownloader-app/main/docs/images/jdownloader-home-assistant.webp)

## Downloads and configuration

| Purpose | In JDownloader | In Home Assistant |
| --- | --- | --- |
| Download directory | `/output/jdownloader` | `/share/jdownloader` |
| JDownloader settings and history | `/config` | Configuration folder for this App |

The download path is the default for a new installation. On an existing installation, check **Settings → General → Download Folder** in JDownloader. A package can also have its own destination. The App retains settings and queues through a restart or rebuild.

Before updating to `0.1.8`, check any custom destinations under `/output`. AppArmor restricts file access within that mount to `/output/jdownloader` and its subdirectories. Move existing files from other `/share` folders on the Home Assistant host and update affected package destinations in JDownloader as needed.

### SMB storage

1. In Home Assistant, open **Settings → System → Storage → Add network storage**.
2. Set **Name** to `jdownloader` and **Usage** to **Share**. Choose **Samba/Windows (CIFS)**.
3. Enter the SMB server under **Server**, the exported share name under **Remote share**, and the credentials for that export.
4. If all downloads must remain on network storage, enable **Require SMB or NFS storage** in the App configuration before starting the App.
5. Start JDownloader, add a small test file, and check that its package destination is under `/output/jdownloader`. Download it and confirm its presence and size on the SMB server after it reaches **Finished** in JDownloader.

With no network mount configured at `/share/jdownloader`, downloads sent to `/output/jdownloader` use local Home Assistant share storage. When an SMB or NFS mount is configured there, those downloads use the server only while the share is mounted and available. A network interruption can cause download errors without switching JDownloader to local storage. Check the network storage state in Home Assistant if a finished file is missing on the server, and confirm the destination of the specific JDownloader package. NFS compatibility requires validation on the target setup.

The option defaults to off for local storage. The App validates its options before creating `/output/jdownloader` and stops on empty, malformed or incorrectly typed options. When network storage is required, the App checks the filesystem behind `/output/jdownloader` at startup and stops without creating a local directory if the destination is missing or its filesystem is not SMB or NFS. This check runs at startup only and does not continuously monitor network storage. Stop the App before removing or changing the mount, then start it again after the mount is ready.

### CIFS write permissions

In the tested HA OS setup, the mounted volume appears as `root:root` with mode `0755`. JDownloader runs as UID/GID `0:0` inside the container to write there. Home Assistant mounts its full `/share` with read and write access at `/output`. Keep the AppArmor profile enabled so that the App can access files in the download directory while other folders on that mount are protected. Remote SMB permissions follow the credentials configured in Home Assistant.

If JDownloader reports **Invalid download directory**, check the share is mounted, the SMB account can write, and the package targets `/output/jdownloader`. Inspect the App logs for errors around `54-ha-output.sh` and `55-jdownloader2.sh`.

If the App log shows `ERROR: Unable to create download directory at ...`, check storage availability and write permissions. If a regular file occupies the destination, inspect it and back it up before making any change.

## Backups and restore

A completed App backup preserves its persistent configuration, including JDownloader settings and history under `/config`, but excludes downloads under `/output/jdownloader`.

- **Local storage:** Files in the local `/share` may be included separately through shared-folder backups.
- **SMB/NFS storage:** Shared-folder backups exclude files on Home Assistant-managed SMB/NFS mounts. Back up those files separately on the file server.

A cold backup temporarily stops a running App. Supervisor attempts to start it again afterwards, but an active download may not resume. After restoring, if you use network storage, verify that it is available and check each package destination before resuming downloads. The restored download list and history may not match files currently on local storage or the network server.

Backups may contain sensitive settings and account information. Protect backup files and keep the Home Assistant recovery key secure.

## Memory and archive extraction

To limit the Java heap, specify a single `-Xmx` value in the App's persistent `/config/JDownloader2.vmoptions` file, for example `-Xmx512m`, and restart the App. The appropriate value depends on your download queue and available RAM. Other parts of the App use memory in addition to the Java heap.

Automatic extraction from an SMB download folder reads the archive over the network and writes the extracted files back. You can disable automatic extraction in JDownloader if you prefer to extract the files on the storage server.

## MyJDownloader and captchas

You can link an existing account in JDownloader's MyJDownloader settings to manage downloads remotely. Some sites require a browser captcha. MyJDownloader and its browser extension can help complete supported challenges on a workstation. Account setup and remote access use the [MyJDownloader service](https://my.jdownloader.org/).

## Ingress or startup errors

If the web interface fails to open, check the App logs for Nginx startup errors and for `all services started`. Open the UI from Home Assistant. The Web server accepts requests through the Supervisor ingress gateway, and VNC TCP is disabled.

Before upgrading the App, migrating, or importing an existing configuration, back up the App. Home Assistant uses a distinct App ID and configuration directory for each repository. The existing local App has ID `local_jdownloader`, and an installation from a GitHub repository will have its own configuration. Plan any transfer of settings while the two instances are stopped to avoid running the same queue twice.
