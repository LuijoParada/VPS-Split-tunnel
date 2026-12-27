using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace VPSTunnelControl
{
    public class MainForm : Form
    {
        private readonly string baseDir;
        private readonly string exePath;
        private readonly string cfgPath;

        private Label lblStatus;
        private Button btnToggle;
        private Label lblDomains;
        private TextBox txtDomains;
        private Button btnSave;

        public MainForm()
        {
            baseDir = AppDomain.CurrentDomain.BaseDirectory;
            exePath = Path.Combine(baseDir, "sing-box.exe");
            cfgPath = Path.Combine(baseDir, "config.json");

            this.Text = "VPS Tunnel - sing-box";
            this.Size = new Size(380, 440);
            this.StartPosition = FormStartPosition.CenterScreen;
            this.FormBorderStyle = FormBorderStyle.FixedSingle;
            this.MaximizeBox = false;
            this.BackColor = Color.FromArgb(24, 24, 27);
            this.ForeColor = Color.White;

            try
            {
                Icon exeIcon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
                if (exeIcon != null)
                {
                    this.Icon = exeIcon;
                }
            }
            catch { }

            lblStatus = new Label();
            lblStatus.Location = new Point(20, 18);
            lblStatus.Size = new Size(325, 25);
            lblStatus.Font = new Font("Segoe UI", 11F, FontStyle.Bold);
            lblStatus.TextAlign = ContentAlignment.MiddleCenter;
            this.Controls.Add(lblStatus);

            btnToggle = new Button();
            btnToggle.Location = new Point(20, 50);
            btnToggle.Size = new Size(325, 50);
            btnToggle.Font = new Font("Segoe UI", 12F, FontStyle.Bold);
            btnToggle.FlatStyle = FlatStyle.Flat;
            btnToggle.FlatAppearance.BorderSize = 0;
            btnToggle.Cursor = Cursors.Hand;
            btnToggle.Click += BtnToggle_Click;
            this.Controls.Add(btnToggle);

            lblDomains = new Label();
            lblDomains.Text = "Domains routed through the VPS (one per line):";
            lblDomains.Location = new Point(20, 118);
            lblDomains.Size = new Size(325, 20);
            lblDomains.Font = new Font("Segoe UI", 9.5F);
            lblDomains.ForeColor = Color.FromArgb(200, 200, 205);
            this.Controls.Add(lblDomains);

            txtDomains = new TextBox();
            txtDomains.Location = new Point(20, 142);
            txtDomains.Size = new Size(325, 195);
            txtDomains.Multiline = true;
            txtDomains.ScrollBars = ScrollBars.Vertical;
            txtDomains.Font = new Font("Consolas", 10F);
            txtDomains.BackColor = Color.FromArgb(39, 39, 42);
            txtDomains.ForeColor = Color.White;
            txtDomains.BorderStyle = BorderStyle.FixedSingle;
            txtDomains.Text = LoadDomains();
            this.Controls.Add(txtDomains);

            btnSave = new Button();
            btnSave.Text = "Save and apply domains";
            btnSave.Location = new Point(20, 348);
            btnSave.Size = new Size(325, 36);
            btnSave.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
            btnSave.BackColor = Color.FromArgb(63, 63, 70);
            btnSave.ForeColor = Color.White;
            btnSave.FlatStyle = FlatStyle.Flat;
            btnSave.FlatAppearance.BorderSize = 0;
            btnSave.Cursor = Cursors.Hand;
            btnSave.Click += BtnSave_Click;
            this.Controls.Add(btnSave);

            this.FormClosing += MainForm_FormClosing;
            RefreshUI();
        }

        private bool IsVpnRunning()
        {
            return Process.GetProcessesByName("sing-box").Length > 0;
        }

        private bool VerifyRequiredFiles()
        {
            if (!File.Exists(exePath))
            {
                MessageBox.Show(
                    "Missing sing-box.exe in:\n" + baseDir + "\n\nPlace sing-box.exe next to VPN-Control.exe.",
                    "File Not Found",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
                return false;
            }
            if (!File.Exists(cfgPath))
            {
                MessageBox.Show(
                    "Missing config.json in:\n" + baseDir + "\n\nCopy config.example.json to config.json and fill in your server details.",
                    "File Not Found",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
                return false;
            }
            return true;
        }

        private void StartVpn()
        {
            if (!VerifyRequiredFiles())
            {
                return;
            }

            if (!IsVpnRunning())
            {
                try
                {
                    ProcessStartInfo psi = new ProcessStartInfo();
                    psi.FileName = exePath;
                    psi.WorkingDirectory = baseDir;
                    psi.Arguments = string.Format("run -c \"{0}\"", cfgPath);
                    psi.WindowStyle = ProcessWindowStyle.Hidden;
                    psi.CreateNoWindow = true;
                    psi.UseShellExecute = false;
                    Process.Start(psi);
                    System.Threading.Thread.Sleep(400);
                }
                catch (Exception ex)
                {
                    MessageBox.Show("Failed to start sing-box:\n" + ex.Message, "Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
            }
        }

        private void StopVpn()
        {
            Process[] procs = Process.GetProcessesByName("sing-box");
            foreach (Process p in procs)
            {
                try
                {
                    p.Kill();
                    p.WaitForExit(2000);
                }
                catch { }
            }
            System.Threading.Thread.Sleep(250);
        }

        private string LoadDomains()
        {
            if (!File.Exists(cfgPath))
            {
                return "";
            }

            try
            {
                string json = File.ReadAllText(cfgPath, Encoding.UTF8);
                JavaScriptSerializer ser = new JavaScriptSerializer();
                Dictionary<string, object> root = ser.Deserialize<Dictionary<string, object>>(json);
                if (root == null || !root.ContainsKey("route"))
                {
                    return "";
                }

                Dictionary<string, object> route = root["route"] as Dictionary<string, object>;
                if (route == null || !route.ContainsKey("rules"))
                {
                    return "";
                }

                ArrayList rules = route["rules"] as ArrayList;
                if (rules == null)
                {
                    return "";
                }

                foreach (object item in rules)
                {
                    Dictionary<string, object> rule = item as Dictionary<string, object>;
                    if (rule != null && rule.ContainsKey("outbound") && Convert.ToString(rule["outbound"]) == "proxy")
                    {
                        if (rule.ContainsKey("domain_suffix"))
                        {
                            ArrayList domains = rule["domain_suffix"] as ArrayList;
                            if (domains != null)
                            {
                                List<string> list = new List<string>();
                                foreach (object d in domains)
                                {
                                    list.Add(Convert.ToString(d));
                                }
                                return string.Join("\r\n", list.ToArray());
                            }
                        }
                    }
                }
            }
            catch { }
            return "";
        }

        private bool SaveDomains(string rawText)
        {
            if (!VerifyRequiredFiles())
            {
                return false;
            }

            List<string> cleanList = new List<string>();
            string[] lines = rawText.Split(new[] { "\r\n", "\n" }, StringSplitOptions.None);
            foreach (string line in lines)
            {
                string d = line.Trim().ToLowerInvariant();
                if (d.StartsWith("https://")) d = d.Substring(8);
                else if (d.StartsWith("http://")) d = d.Substring(7);
                if (d.StartsWith("domain:")) d = d.Substring(7);
                int slashIdx = d.IndexOf('/');
                if (slashIdx >= 0) d = d.Substring(0, slashIdx);
                d = d.TrimStart('.');

                if (!string.IsNullOrEmpty(d) && !cleanList.Contains(d))
                {
                    cleanList.Add(d);
                }
            }

            try
            {
                string json = File.ReadAllText(cfgPath, Encoding.UTF8);
                JavaScriptSerializer ser = new JavaScriptSerializer();
                Dictionary<string, object> root = ser.Deserialize<Dictionary<string, object>>(json);

                if (root != null && root.ContainsKey("dns"))
                {
                    Dictionary<string, object> dns = root["dns"] as Dictionary<string, object>;
                    if (dns != null && dns.ContainsKey("rules"))
                    {
                        ArrayList dnsRules = dns["rules"] as ArrayList;
                        if (dnsRules != null && dnsRules.Count > 0)
                        {
                            Dictionary<string, object> firstDnsRule = dnsRules[0] as Dictionary<string, object>;
                            if (firstDnsRule != null)
                            {
                                firstDnsRule["domain_suffix"] = cleanList.ToArray();
                            }
                        }
                    }
                }

                if (root != null && root.ContainsKey("route"))
                {
                    Dictionary<string, object> route = root["route"] as Dictionary<string, object>;
                    if (route != null && route.ContainsKey("rules"))
                    {
                        ArrayList routeRules = route["rules"] as ArrayList;
                        if (routeRules != null)
                        {
                            foreach (object item in routeRules)
                            {
                                Dictionary<string, object> rule = item as Dictionary<string, object>;
                                if (rule != null && rule.ContainsKey("outbound") && Convert.ToString(rule["outbound"]) == "proxy")
                                {
                                    rule["domain_suffix"] = cleanList.ToArray();
                                    break;
                                }
                            }
                        }
                    }
                }

                string updatedJson = FormatJson(ser.Serialize(root));
                File.WriteAllText(cfgPath, updatedJson, new UTF8Encoding(false));

                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = exePath;
                psi.WorkingDirectory = baseDir;
                psi.Arguments = string.Format("check -c \"{0}\"", cfgPath);
                psi.RedirectStandardError = true;
                psi.RedirectStandardOutput = true;
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                using (Process chk = Process.Start(psi))
                {
                    string output = chk.StandardError.ReadToEnd() + chk.StandardOutput.ReadToEnd();
                    chk.WaitForExit();
                    if (chk.ExitCode != 0)
                    {
                        MessageBox.Show("Invalid config.json:\n" + output, "Validation Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                        return false;
                    }
                }
                return true;
            }
            catch (Exception ex)
            {
                MessageBox.Show("Error saving domains:\n" + ex.Message, "Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return false;
            }
        }

        private string FormatJson(string json)
        {
            StringBuilder sb = new StringBuilder();
            int indent = 0;
            bool inQuotes = false;

            for (int i = 0; i < json.Length; i++)
            {
                char ch = json[i];
                if (ch == '"')
                {
                    int backslashes = 0;
                    for (int k = i - 1; k >= 0 && json[k] == '\\'; k--)
                    {
                        backslashes++;
                    }
                    if (backslashes % 2 == 0)
                    {
                        inQuotes = !inQuotes;
                    }
                    sb.Append(ch);
                }
                else if (!inQuotes)
                {
                    if (ch == '{' || ch == '[')
                    {
                        sb.Append(ch);
                        sb.Append("\r\n");
                        indent++;
                        sb.Append(new string(' ', indent * 2));
                    }
                    else if (ch == '}' || ch == ']')
                    {
                        sb.Append("\r\n");
                        indent--;
                        sb.Append(new string(' ', indent * 2));
                        sb.Append(ch);
                    }
                    else if (ch == ',')
                    {
                        sb.Append(ch);
                        sb.Append("\r\n");
                        sb.Append(new string(' ', indent * 2));
                    }
                    else if (ch == ':')
                    {
                        sb.Append(": ");
                    }
                    else if (!char.IsWhiteSpace(ch))
                    {
                        sb.Append(ch);
                    }
                }
                else
                {
                    sb.Append(ch);
                }
            }
            return sb.ToString();
        }

        private void RefreshUI()
        {
            if (IsVpnRunning())
            {
                lblStatus.Text = "\u25CF CONNECTED (VPS)";
                lblStatus.ForeColor = Color.FromArgb(74, 222, 128);
                btnToggle.Text = "DISCONNECT";
                btnToggle.BackColor = Color.FromArgb(220, 38, 38);
                btnToggle.ForeColor = Color.White;
            }
            else
            {
                lblStatus.Text = "\u25CB DISCONNECTED (Local Network)";
                lblStatus.ForeColor = Color.FromArgb(161, 161, 170);
                btnToggle.Text = "CONNECT";
                btnToggle.BackColor = Color.FromArgb(22, 163, 74);
                btnToggle.ForeColor = Color.White;
            }
        }

        private void BtnToggle_Click(object sender, EventArgs e)
        {
            if (IsVpnRunning()) StopVpn();
            else StartVpn();
            RefreshUI();
        }

        private void BtnSave_Click(object sender, EventArgs e)
        {
            bool wasRunning = IsVpnRunning();
            if (SaveDomains(txtDomains.Text))
            {
                txtDomains.Text = LoadDomains();
                if (wasRunning)
                {
                    StopVpn();
                    StartVpn();
                }
                RefreshUI();
                MessageBox.Show("Domains updated successfully.", "Done", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
        }

        private void MainForm_FormClosing(object sender, FormClosingEventArgs e)
        {
            StopVpn();
        }

        [STAThread]
        public static void Main()
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
        }
    }
}
