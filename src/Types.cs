using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

// One game in the list. The window updates itself when these properties change
public class GameRow : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler PropertyChanged;

    public string Id { get; set; }
    public string Name { get; set; }
    public object Game { get; set; }

    // Goes up whenever a game is ticked or unticked, including by a screen reader
    public static int TickChanges;

    string state = "New", detail = "";
    bool isChecked, locked;
    object image;

    // New, Validated, Blacklisted, NotInstalled, Waiting, Working, Skipped or Failed
    public string State { get { return state; } }
    public object Image { get { return image; } set { image = value; Changed("Image"); } }
    public bool IsChecked { get { return isChecked; } set { isChecked = value && CanTick; TickChanges++; ChangedAll(); } }
    public bool Locked { get { return locked; } set { locked = value; ChangedAll(); } }

    bool CanTick { get { return state != "Blacklisted" && state != "NotInstalled"; } }
    public bool CanSelect { get { return !locked && CanTick; } }
    public bool CanBlacklist { get { return !locked; } }
    public string BlacklistTip { get { return (state == "Blacklisted" ? "Allow validating " : "Never validate ") + Name; } }

    public string StatusText
    {
        get
        {
            if (detail != "") return detail;
            switch (state)
            {
                case "Validated": return "Validated";
                case "Blacklisted": return "Never validated (blacklisted)";
                case "NotInstalled": return "Not fully installed";
                case "Waiting": return "Waiting";
                case "Working": return "Validating";
                default: return "Not validated yet";
            }
        }
    }

    public string AccessibleName { get { return Name + ", " + (isChecked ? "ticked" : "not ticked") + ", " + StatusText; } }

    public void SetState(string newState, string newDetail)
    {
        state = newState;
        detail = newDetail ?? "";
        if (!CanTick) isChecked = false;
        ChangedAll();
    }

    void ChangedAll()
    {
        foreach (string name in new[] { "State", "StatusText", "IsChecked", "CanSelect", "CanBlacklist", "BlacklistTip", "AccessibleName" }) Changed(name);
    }

    void Changed(string name)
    {
        if (PropertyChanged != null) PropertyChanged(this, new PropertyChangedEventArgs(name));
    }
}

public static class NativeWindow
{
    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    public static extern int SetCurrentProcessExplicitAppUserModelID(string id);
}
