using System;
using System.Collections;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Reflection;
using System.Threading;
using System.Windows;

// The exe. It contains the files in this folder, and runs Gui.ps1 with the Windows PowerShell engine that is part of Windows
static class Program
{
    [STAThread]
    static int Main()
    {
        try
        {
            var files = new Hashtable(StringComparer.OrdinalIgnoreCase);
            Assembly app = Assembly.GetExecutingAssembly();
            foreach (string name in app.GetManifestResourceNames())
            {
                using (Stream stream = app.GetManifestResourceStream(name))
                using (var copy = new MemoryStream())
                {
                    stream.CopyTo(copy);
                    files[name] = copy.ToArray();
                }
            }
            string script = new StreamReader(new MemoryStream((byte[])files["Gui.ps1"])).ReadToEnd();

            using (Runspace runspace = RunspaceFactory.CreateRunspace())
            {
                // The window has to run on this thread
                runspace.ApartmentState = ApartmentState.STA;
                runspace.ThreadOptions = PSThreadOptions.UseCurrentThread;
                runspace.Open();
                using (PowerShell shell = PowerShell.Create())
                {
                    shell.Runspace = runspace;
                    shell.AddScript(script)
                        .AddParameter("AppDir", Path.GetDirectoryName(app.Location))
                        .AddParameter("AppFiles", files);
                    shell.Invoke();
                }
            }
            return files.ContainsKey("Failed") ? 1 : 0; // Set by Gui.ps1 when it couldn't start
        }
        catch (Exception error)
        {
            MessageBox.Show("Something went wrong:\n\n" + error.GetBaseException().Message, "Bulk Steam Validator",
                MessageBoxButton.OK, MessageBoxImage.Error);
            return 1;
        }
    }
}
