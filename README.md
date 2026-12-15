# Floating Pill

<img src="Resources/AppIcon.png" alt="Floating Pill app icon" width="96">

A small, floating macOS app for chatting with OpenAI. The app appears as **ChatGPT** on your Mac. Floating Pill is an independent project and is not affiliated with OpenAI.

## Install

**[Download for Apple silicon](https://github.com/oscarceran-art/floating-pill/releases/latest/download/Floating-Pill-macOS-arm64.zip)** · [All releases](https://github.com/oscarceran-art/floating-pill/releases)

1. Download and unzip the release. Drag **ChatGPT.app** into **Applications**.
2. Open the app and look for the floating pill near the top of your screen.
3. **Option-click → Settings**. Choose **ChatGPT Subscription** and authorize plan usage in your browser, or select **OpenAI API Key**, paste a project key, and choose **Save Key**.

The download requires an Apple silicon Mac with macOS 14 or later. The release is ad-hoc signed and Apple has not notarized it. macOS may require first-launch approval. [Apple’s guide to opening downloaded apps](https://support.apple.com/en-us/102445)

## Use the pill

| Action | What it does |
| --- | --- |
| Click the pill, type, and press Return | Send a message and show the complete reply when it’s ready |
| Type in **Follow up…** | Continue the current conversation |
| Click outside the response | Close the response and start fresh on the next regular send |
| Command-click the pill | Open Recent Chats to preview, reopen, or delete a conversation |
| Option-click the pill | Change reasoning, pick an avatar, edit its system prompt, or open Settings |
| Click the avatar | Open weekly usage and spending statistics |
| Drag the pill | Move it to a new position |

Replies render Markdown. The app requests GPT‑6 Luna and checks model availability for the connected ChatGPT account before sending. API usage is billed separately from a ChatGPT subscription. In subscription mode, the spending card shows an estimated API equivalent. Exact project billing in API mode requires an organization admin key and project ID. [OpenAI billing overview](https://help.openai.com/en/articles/9039756-managing-billing-for-chatgpt-and-the-api-platform)

Chat history and avatar preferences are stored locally. Credentials are stored in macOS Keychain. Prompts, prior turns used as context, and the selected avatar’s instructions are sent to OpenAI to generate replies.

## Build from source

Install a current Xcode or Command Line Tools with a macOS SDK that includes Liquid Glass APIs. Use `./run.sh` to build and launch, or `./run.sh --package` to create a ZIP under `dist/`. Run `Tools/check-pill.sh` on a Mac with a graphical session for local interaction and rendering checks. The checks use fixtures for OpenAI responses.

## Credits

Avatar rendering uses [Open Bot Avatar](https://github.com/DominikScholz/open-bot-avatar) under its [MIT license](Resources/OpenBotAvatars/LICENSE). The bundled Inter typeface uses the [SIL Open Font License](Fonts/OFL.txt).
