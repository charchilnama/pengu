using Microsoft.UI.Xaml.Controls;

namespace Pengu.Pet;

// Phase 4: the General page's Chat group (Mac: Sources/Pengu/Chat/ChatSettingsSection.swift).
internal sealed partial class PanelWindow
{
    void BuildChatSection(StackPanel page)
    {
        // Mac caption, with "this PC" for "this Mac". The dictation switch comes with dictation (phase 6).
        var g = Group(page, "Chat", caption:
            "Chat runs the `claude` command on this PC, read-only. Dropping a file on Pengu adds its path to the chat box; Pengu never reads the file itself.");
        const string label = "Chat with Pengu (uses your Claude Code login)";
        var t = new ToggleSwitch { OnContent = label, OffContent = label, IsOn = ChatCard.Enabled };
        t.Toggled += (_, _) => { if (!updating && t.IsOn != ChatCard.Enabled) ChatCard.SetEnabled(t.IsOn); };
        refreshers.Add(_ => { if (t.IsOn != ChatCard.Enabled) t.IsOn = ChatCard.Enabled; });
        Add(g, t);
    }
}
