# Ollama iGPU Acceleration

Run a local model on LattePanda Sigma 2 with Ollama and the Intel Arc iGPU through Vulkan. Ollama uses its own model downloads and local API.

For the OpenVINO deployment option: [Local OVMS Deployment](local_ai_ovms.md).

Tested with Ollama **0.40.21**.

## Prerequisites

- Ubuntu 26.04 LTS, or Ubuntu 24.04.4 or later with the HWE kernel. See [Linux Installation](os_linux.md).
- Complete the [Intel GPU Compute Driver](os_linux.md#intel-gpu-compute-driver) setup, including user permissions.
- A user account with `sudo` access.
- Internet access and enough disk space and memory for the selected model.

Run the commands below as your normal Ubuntu user, using `sudo` where shown. If the drivers are already installed, continue with the Vulkan packages.

## Install Vulkan Runtime

1. **Install the Vulkan Packages**

    ```bash
    sudo apt update
    sudo apt install -y curl ca-certificates zstd pciutils libvulkan1 mesa-vulkan-drivers vulkan-tools
    ```

    These packages provide the download tools, Vulkan runtime, and GPU diagnostics.

2. **Check User Permissions**

    ```bash
    id -nG
    ```

    The output should include `render`. If it is missing, add your user to the group, then log out and log back in before continuing:

    ```bash
    sudo usermod -aG render "$USER"
    ```

3. **Check Vulkan Device Detection**

    ```bash
    vulkaninfo --summary
    ```

    The output should list the Intel Arc GPU as a physical device. A software device such as `llvmpipe` alone does not confirm GPU acceleration.

    ![ollama_vulkan_devices](../../assets/images/Sigma2/ollama_vulkan_devices.webp){width="600"}

## Install Ollama

1. **Run the Official Installer**

    If Ollama is already installed, continue with step 2.

    ```bash
    curl -fsSL https://ollama.com/install.sh | sh
    ```

    The installer creates the `ollama` service account and grants it `render` and `video` group access.

    !!! note
        A `No NVIDIA/AMD GPU detected` message can appear on Intel systems; verify Vulkan acceleration after loading the model.

2. **Enable the iGPU and Start Ollama**

    Allow Ollama to use the Intel iGPU:

    ```bash
    sudo mkdir -p /etc/systemd/system/ollama.service.d
    printf '[Service]\nEnvironment="OLLAMA_IGPU_ENABLE=1"\n' |
      sudo tee /etc/systemd/system/ollama.service.d/zz-sigma2-igpu.conf >/dev/null

    sudo systemctl daemon-reload
    sudo systemctl enable ollama
    sudo systemctl restart ollama
    ```

3. **Check the Version and API**

    ```bash
    ollama --version
    ```

    ![ollama_version](../../assets/images/Sigma2/ollama_version.webp){width="600"}

    Check that the API responds:

    ```bash
    curl -fsS http://localhost:11434/api/version
    ```

    The API should return a JSON `version` value. If the connection is refused after restarting, wait a few seconds and retry before continuing.

    The local API is available at `http://localhost:11434`, separate from OVMS on port `8080`.

Official references: [Linux installation](https://docs.ollama.com/linux) and [Vulkan GPU support](https://docs.ollama.com/gpu#vulkan-gpu-support).

## Download and Run a Model

!!! note "Other Local AI Services"
    Before loading the model, stop OVMS or other loaded models to free memory. For OVMS, use its matching stop shortcut, or press `Ctrl + C` in the terminal where it was started.

1. **Download the Model**

    This example uses Qwen3.6 35B from the Ollama library. The download is approximately 23 GB.

    ```bash
    ollama pull qwen3.6:35b
    ```

    Wait for `success` to confirm that the download is complete.

    ![ollama_model_download](../../assets/images/Sigma2/ollama_model_download.webp){width="600"}

    Ollama downloads its own model package. The OpenVINO model used by OVMS cannot be reused directly.

    Model details: [Qwen3.6 35B](https://ollama.com/library/qwen3.6:35b).

2. **Try a Conversation**

    ```bash
    ollama run qwen3.6:35b
    ```

    Enter `Hello, introduce yourself briefly.` After receiving a reply, keep this conversation open for the GPU checks below.

    ![ollama_chat_prompt](../../assets/images/Sigma2/ollama_chat_prompt.webp){width="600"}

    ![ollama_chat_response](../../assets/images/Sigma2/ollama_chat_response.webp){width="600"}

    !!! tip "Use a Local GGUF File"
        Ollama can also import a compatible GGUF model.

        Official instructions: [Importing a Model](https://docs.ollama.com/import).

## Verify GPU Acceleration

1. **Check the Loaded Model**

    Leave the conversation running and open another terminal:

    ```bash
    ollama ps
    ```

    Check the `PROCESSOR` column:

    - `100% GPU`: The entire model is loaded onto the GPU.
    - CPU/GPU split, such as `1%/99% CPU/GPU`: GPU acceleration is working with partial offload.
    - `100% CPU`: The model runs on the CPU only.

    ![ollama_gpu_offload](../../assets/images/Sigma2/ollama_gpu_offload.webp){width="600"}

2. **Confirm the Selected Device**

    ```bash
    sudo journalctl -u ollama -b --no-pager -o cat |
      grep -Ei 'inference compute|selecting.*GPU|offload|dropping integrated GPU' |
      tail -n 20
    ```

    Look for `library=Vulkan` and the Intel Arc GPU name together. The percentages in `ollama ps` describe model placement, not live GPU utilization.

    ![ollama_vulkan_log](../../assets/images/Sigma2/ollama_vulkan_log.webp){width="600"}

## Stopping the Service

1. **Exit the Conversation**

    Return to the conversation terminal and enter `/bye`. This exits the conversation without stopping the Ollama service.

2. **Unload the Model**

    To release the model's memory, run:

    ```bash
    ollama stop qwen3.6:35b
    ```

3. **Stop Ollama**

    To stop the background service as well, run:

    ```bash
    sudo systemctl stop ollama
    ```

    Start it again with `sudo systemctl start ollama` before running a model.

## Troubleshooting

- **Intel GPU is not detected or Vulkan fails** - complete the GPU driver and Vulkan installation, then run `vulkaninfo --summary`. The output should include Intel Arc.
- **Cannot connect to Ollama** - run `sudo systemctl start ollama`, wait a few seconds, then retry the API check. If port `11434` is already in use, use the existing service instead of running `ollama serve`.
- **Model download fails** - for `redirect target not allowed`, check your proxy and DNS settings, or switch to another network and retry.
- **The model runs on CPU only** - enable `OLLAMA_IGPU_ENABLE=1` using the commands in **Enable the iGPU and Start Ollama**, then run the model again and check `ollama ps`.
- **GPU access is denied** - update the Ollama service account's permissions and restart it:

    ```bash
    sudo usermod -aG render,video ollama
    sudo systemctl restart ollama
    ```

    Run the model again and check `ollama ps`.

------

[**:simple-discord: Join our Discord**](https://discord.gg/k6YPYQgmHt){ .md-button .md-button--primary }
