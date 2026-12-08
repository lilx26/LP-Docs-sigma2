# OpenClaw Setup

Set up OpenClaw on LattePanda Sigma 2 using the local Qwen model served by OVMS. Use the supplied configuration files or follow the interactive setup below.

For the pre-installed system: [Pre-installed AI](local_ai_getting_started.md).

## Prerequisites

- Ubuntu with Internet access and a user account with `sudo` access.
- A working `qwen` API at `http://localhost:8080/v3`.

Set up OVMS first: [Local OVMS Deployment](local_ai_ovms.md).

Run the commands below as your normal Ubuntu user, using `sudo` where shown.

## Install Node.js

Use Node.js `24.16.0` or later on the 24.x line, or `26.1.0` or later on the 26.x line. If a supported Node.js version and npm are already installed, continue with step 3.

1. **Install System Dependencies**

    ```bash
    sudo apt update
    sudo apt install -y curl ca-certificates gnupg git
    ```

2. **Install Node.js LTS**

    Install Node.js 24 LTS:

    ```bash
    curl -fsSL https://deb.nodesource.com/setup_24.x | sudo -E bash -
    sudo apt install -y nodejs
    ```

3. **Check Node.js and npm**

    ```bash
    node --version
    npm --version
    ```

    Both commands should print a version number.

    ![openclaw_node_npm_versions](../../assets/images/Sigma2/openclaw_node_npm_versions.webp){width="600"}

## Install OpenClaw

If OpenClaw is already installed, check its version in step 2, then continue with configuration.

1. **Run the Official Installer**

    Install OpenClaw `2026.12.1`, the version used in this guide:

    ```bash
    curl -fsSL https://openclaw.ai/install.sh | bash -s -- --version 2026.12.1 --no-onboard
    ```

2. **Check the Installation**

    ```bash
    openclaw --version
    ```

    The output should show `2026.12.1`. Versions on pre-installed systems may differ.

    ![openclaw_version](../../assets/images/Sigma2/openclaw_version.webp){width="600"}

## Configure the Local Model

Choose **Preconfigured Files** for the quickest setup, or **Interactive Configuration** to enter the connection settings yourself.

!!! note "Existing Setup"
    Stop a running Gateway before changing its configuration. For an existing Gateway system service, follow the steps in **Troubleshooting** first.

=== "Preconfigured Files"

    1. **Download the Configuration**

        Download the package to `~/Downloads/`:

        [Download OpenClaw Configuration](../../assets/configs/sigma2_edition/openclaw/sigma2-openclaw-config.tar.gz){ .md-button download="sigma2-openclaw-config.tar.gz" }

    2. **Apply the Configuration**

        ```bash
        tar -xzf ~/Downloads/sigma2-openclaw-config.tar.gz -C ~/Downloads && \
          node ~/Downloads/sigma2-openclaw-config/apply-openclaw-config.cjs
        ```

        The script backs up existing files, saves the configuration to `~/.openclaw/`, and sets up paths and a Gateway token for your machine.

        Continue with **Start OpenClaw** below.

=== "Interactive Configuration"

    The steps below follow the OpenClaw `2026.12.1` interface.

    1. **Open the Custom Provider Settings**

        Run:

        ```bash
        openclaw configure
        ```

        | Prompt | Selection |
        | :--- | :--- |
        | Where will the Gateway run? | **Local (this machine)** |
        | What do you want to configure? | **Model** |
        | Model/auth provider | **More...** → **Custom Provider** |

        <!-- Screenshot: Model menu, More, and Custom Provider selection -->

    2. **Configure the OVMS Connection**

        | Prompt | Selection / Value |
        | :--- | :--- |
        | API Base URL | `http://localhost:8080/v3` |
        | How do you want to provide this API key? | **Paste API key now** |
        | API Key (leave blank if not required) | Leave blank; OVMS does not require a key |
        | Endpoint compatibility | **OpenAI-compatible** |
        | Model ID | `qwen` |
        | Endpoint ID | Keep `custom-localhost-8080` |
        | Model alias (optional) | Leave blank |

        ![openclaw_ovms_connection](../../assets/images/Sigma2/openclaw_ovms_connection.webp){width="600"}

        After filling in the values above, select **Done** when **What do you want to configure?** appears again. `Configuration updated` confirms that the settings are saved.

        ![openclaw_configuration_saved](../../assets/images/Sigma2/openclaw_configuration_saved.webp){width="600"}

        !!! note
            `Gateway: not detected (connect ECONNREFUSED 127.0.0.1:18789)` is expected before the Gateway has been started.

    3. **Complete the Configuration**

        Run all the commands below. They select the local model, set its limits, and configure the local Gateway.

        ```bash
        openclaw config set models.providers.custom-localhost-8080.models \
          '[{"id":"qwen","name":"qwen (Custom Provider)","contextWindow":128000,"maxTokens":4096,"reasoning":false,"input":["text"],"cost":{"input":0,"output":0,"cacheRead":0,"cacheWrite":0}}]' --strict-json
        openclaw config set 'agents.defaults.models["custom-localhost-8080/qwen"].params' \
          '{"chat_template_kwargs":{"enable_thinking":false,"preserve_thinking":false}}' --strict-json
        openclaw models set custom-localhost-8080/qwen
        openclaw config set gateway.mode local
        openclaw config set gateway.bind loopback
        openclaw config set gateway.port 18789
        openclaw config set gateway.auth.mode token
        openclaw config set gateway.auth.token "$(node -p 'require("node:crypto").randomBytes(32).toString("hex")')"
        ```

        Continue with **Start OpenClaw** below.

Both methods use a context window of `128000` tokens, a maximum output of `4096` tokens, and thinking disabled. The Gateway is accessible only on this machine, with token authentication.

The preconfigured files also include plugin and optional skill settings.

## Start OpenClaw

1. **Check the Configuration**

    ```bash
    openclaw config validate
    ```

    Continue when validation reports no errors.

    ![openclaw_configuration_valid](../../assets/images/Sigma2/openclaw_configuration_valid.webp){width="600"}

2. **Install the Desktop Shortcuts**

    Download the package to `~/Downloads/`:

    [Download AI Assistant Shortcuts](../../assets/scripts/sigma2_edition/sigma2-ai-assistant.tar.gz){ .md-button download="sigma2-ai-assistant.tar.gz" }

    Run these commands to install the scripts in your Home folder and the shortcuts on your Desktop:

    ```bash
    tar -xzf ~/Downloads/sigma2-ai-assistant.tar.gz -C ~/Downloads
    bash ~/Downloads/sigma2-ai-assistant/install-shortcuts.sh
    ```

    The installer sets file permissions and marks the shortcuts as trusted. If it asks you to, right-click the shortcuts and select **Allow Launching**.

3. **Start the Assistant**

    Stop any manually started OVMS or Gateway with `Ctrl + C` in its terminal first. Double-click **🔮 Start AI Assistant**.

    The script waits for OVMS and OpenClaw to be ready, then opens the Dashboard with browser authentication. **✅ AI services are ready** confirms startup. Closing the terminal window leaves the services running.

    To reopen the Dashboard after closing it, double-click **Start AI Assistant** again.

    <!-- Screenshot: Start AI Assistant and Stop AI Assistant shortcuts and successful startup terminal -->

## Try a Conversation

In the Dashboard opened by the start shortcut, send `Hello, introduce yourself briefly.` A reply from `custom-localhost-8080/qwen` confirms that OpenClaw can use the local model.

<!-- Screenshot: OpenClaw Dashboard and a reply from the local qwen model -->

## Stopping the Service

Double-click **💤 Stop AI Assistant** to stop OpenClaw and OVMS. Closing the Dashboard does not stop the services. Use the start shortcut again after restarting Ubuntu.

Logs: `~/openclaw.log` and `~/ovms.log`.

??? tip "Run OpenClaw from a Terminal"
    Start OVMS first and keep it running. Then run:

    ```bash
    openclaw gateway run
    ```

    Keep this terminal open. In another terminal, run `openclaw dashboard` to open the web interface. Press `Ctrl + C` in the Gateway terminal to stop OpenClaw; OVMS remains running.

## Troubleshooting

- **Installation reports missing build tools** - run the commands below, then rerun the installer:

    ```bash
    sudo apt install -y build-essential python3 cmake
    ```

- **OpenClaw command is not found** - if the installer used `~/.npm-global/`, run these commands, then check `openclaw --version` again:

    ```bash
    export PATH="$HOME/.npm-global/bin:$PATH"
    grep -qxF 'export PATH="$HOME/.npm-global/bin:$PATH"' ~/.bashrc || \
      printf '\n%s\n' 'export PATH="$HOME/.npm-global/bin:$PATH"' >> ~/.bashrc
    ```

- **An existing Gateway service is installed** - run the commands below before configuring OpenClaw and using the desktop shortcuts. Your configuration and workspace are kept.

    ```bash
    openclaw gateway stop
    openclaw gateway uninstall
    ```

- **Port 8080 or 18789 is occupied** - stop any manually started OVMS or Gateway in its original terminal with `Ctrl + C`. For services started by the shortcuts, use **Stop AI Assistant**, then start again. Check `~/ovms.log` and `~/openclaw.log` for details.
- **Dashboard asks for authentication** - use the browser tab opened by **Start AI Assistant**, under the same Ubuntu user that configured OpenClaw. An existing token does not need to be regenerated.
- **Dashboard opens but no answer arrives** - confirm that OVMS can answer a chat request at `http://localhost:8080/v3`, check the selected model, and review `~/ovms.log` and `~/openclaw.log`.

Official guides:

- [Installation guide](https://docs.openclaw.ai/install) — installation help.
- [Model parameters](https://docs.openclaw.ai/gateway/config-agents/models) — context, output limits, and request options.
- [Configuration reference](https://docs.openclaw.ai/gateway/configuration-reference) — Gateway, plugins, and skills.

------

[**:simple-discord: Join our Discord**](https://discord.gg/k6YPYQgmHt){ .md-button .md-button--primary }
