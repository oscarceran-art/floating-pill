# Floating Pill for Windows

Extract the ZIP and run FloatingPill.exe on Windows 10 or 11 with .NET Framework 4.8. The executable is unsigned.

Save your OpenAI API key in Settings. API usage is billed separately. Change the model if your account lacks access to gpt-6-luna. Press Enter to chat, drag the logo to move, use the menu to reopen conversations, and press Esc to start fresh. Quit from Settings.

The current conversation is sent to OpenAI with each message. Windows protects the key and history for the current user in %LOCALAPPDATA%\FloatingPill. History is shared across key changes. Clear it from the menu before switching users.

This lightweight edition uses translucent WPF panels and plain text. Subscription login, avatars and usage statistics are omitted. Build with msbuild Windows/FloatingPill.csproj -restore -p:Configuration=Release on Windows with the .NET Framework 4.8 targeting pack.
