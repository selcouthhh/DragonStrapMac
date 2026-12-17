using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Windows.Forms;

// Dragon Strap Mac KeyGen for Windows — OWNER ONLY.
// Mints the same v4 license / v5 premium keys as the original KeyGen, signed
// with the EC private key in %USERPROFILE%\.ssh\dragonstrap-ec-private.pkcs8.
// The Mac app (v1.19.9+) trusts that key, so these activate on Mac and PC.
// Keys are universal by default; paste a Mac's 32-char machine hash (shown by
// the Mac app's license status) into the machine field for a Mac-bound key.
//
// CLI mode mirrors the original KeyGen:
//   DragonStrapMacKeyGen <days> [label|machineHash]
//   DragonStrapMacKeyGen premium <days> [label|machineHash]
//   DragonStrapMacKeyGen machineid | verify <key> | newkey
//   DragonStrapMacKeyGen restrict-all | activate-all | restrict <key>
//   (no args -> GUI)

internal static class Mint
{
    public static string EcPath()
    {
        var env = Environment.GetEnvironmentVariable("DRAGONSTRAP_EC_KEY");
        if (!string.IsNullOrWhiteSpace(env)) return env;
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".ssh", "dragonstrap-ec-private.pkcs8");
    }

    private static string StatePath() => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".ssh", "dragonstrap-keygen-state.json");
    private static string ManifestLocalPath() => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".ssh", "dragonstrap-revoked.json");
    private const string RevocationUrl = "https://mantledb.sh/v2/dragonstrap/revoked";

    public sealed class State
    {
        public int generation { get; set; }
        public int manifestGen { get; set; } = -1;
        public List<string> revokedHashes { get; set; } = new();
    }

    public static State LoadState()
    {
        try
        {
            var path = StatePath();
            if (!File.Exists(path)) return new State();
            var node = JsonNode.Parse(File.ReadAllText(path)) as JsonObject;
            var s = new State { generation = node?["generation"]?.GetValue<int>() ?? 0, manifestGen = node?["manifestGen"]?.GetValue<int>() ?? -1 };
            if (node?["revokedHashes"] is JsonArray arr)
                foreach (var h in arr) { var v = h?.GetValue<string>() ?? ""; if (v.Length > 0) s.revokedHashes.Add(v); }
            return s;
        }
        catch { return new State(); }
    }

    private static void SaveState(State s)
    {
        var node = new JsonObject
        {
            ["generation"] = s.generation,
            ["manifestGen"] = s.manifestGen,
            ["revokedHashes"] = JsonSerializer.SerializeToNode(s.revokedHashes),
        };
        Directory.CreateDirectory(Path.GetDirectoryName(StatePath())!);
        File.WriteAllText(StatePath(), node.ToJsonString(new System.Text.Json.JsonSerializerOptions { WriteIndented = true }), new UTF8Encoding(false));
    }

    private static int EffectiveManifestGen(State s) => s.manifestGen < 0 ? s.generation : s.manifestGen;

    public static ECDsa LoadEc()
    {
        var p = EcPath();
        if (!File.Exists(p)) throw new FileNotFoundException("EC private key not found at " + p + ". Copy dragonstrap-ec-private.pkcs8 into .ssh first.");
        var ec = ECDsa.Create();
        ec.ImportPkcs8PrivateKey(Convert.FromBase64String(File.ReadAllText(p).Trim()), out _);
        return ec;
    }

    private static byte[] MachBytes(string machValue)
    {
        if (machValue == "*") return new byte[] { 0 };
        var mh = Convert.FromHexString(machValue.PadRight(32, '0')[..32]);
        var list = new List<byte> { (byte)mh.Length };
        list.AddRange(mh);
        return list.ToArray();
    }

    public static string MakeLicenseKey(int days, string mach)
    {
        long exp = days == 0 ? 4102444800 : DateTimeOffset.UtcNow.AddDays(days).ToUnixTimeSeconds();
        var gen = LoadState().generation;
        var payload = new List<byte> { 4, (byte)'D', (byte)'S' };
        payload.AddRange(BitConverter.GetBytes((uint)exp));
        payload.AddRange(BitConverter.GetBytes((uint)gen));
        payload.AddRange(MachBytes(mach));
        payload.AddRange(RandomNumberGenerator.GetBytes(8));
        using var ec = LoadEc();
        var sig = ec.SignData(payload.ToArray(), HashAlgorithmName.SHA256);
        return Convert.ToBase64String(payload.ToArray()) + "." + Convert.ToBase64String(sig);
    }

    public static string MakePremiumKey(int days, string mach)
    {
        long exp = days == 0 ? 4102444800 : DateTimeOffset.UtcNow.AddDays(days).ToUnixTimeSeconds();
        var gen = LoadState().generation;
        var payload = new List<byte> { 5, (byte)'P', (byte)'R' };
        payload.AddRange(BitConverter.GetBytes((uint)exp));
        payload.AddRange(BitConverter.GetBytes((uint)gen));
        payload.AddRange(MachBytes(mach));
        payload.AddRange(RandomNumberGenerator.GetBytes(4));
        using var ec = LoadEc();
        var sig = ec.SignData(payload.ToArray(), HashAlgorithmName.SHA256);
        return "DS-" + Convert.ToBase64String(payload.ToArray()) + "." + Convert.ToBase64String(sig);
    }

    public static string Grouped(string s)
    {
        var sb = new StringBuilder();
        for (var i = 0; i < s.Length; i++)
        {
            if (i > 0 && i % 4 == 0) sb.Append('-');
            sb.Append(s[i]);
        }
        return sb.ToString();
    }

    public static string MachineHash()
    {
        var guid = "";
        try
        {
            using var key = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Cryptography");
            guid = key?.GetValue("MachineGuid") as string ?? "";
        }
        catch { }
        if (guid.Length == 0) guid = Environment.MachineName;
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(guid));
        return Convert.ToHexString(hash)[..32].ToLowerInvariant();
    }

    public static string NormalizeForHash(string raw)
    {
        var cleaned = new string((raw ?? "").Where(c => !char.IsWhiteSpace(c) && c != '-').ToArray());
        if (cleaned.StartsWith("DS", StringComparison.OrdinalIgnoreCase)) cleaned = cleaned[2..];
        return cleaned;
    }

    public static string KeyHash(string raw) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(NormalizeForHash(raw)))).ToLowerInvariant();

    private static string BuildManifest(State s)
    {
        var hashes = s.revokedHashes
            .Select(h => h.Trim().ToLowerInvariant())
            .Where(h => h.Length > 0)
            .Distinct(StringComparer.Ordinal)
            .OrderBy(h => h, StringComparer.Ordinal)
            .ToList();
        var gen = EffectiveManifestGen(s);
        var canonical = $"DS-REVOKE-v1|gen={gen}|keys={string.Join(",", hashes)}";
        using var ec = LoadEc();
        var sig = ec.SignData(Encoding.UTF8.GetBytes(canonical), HashAlgorithmName.SHA256);
        var node = new JsonObject
        {
            ["gen"] = gen,
            ["keys"] = JsonSerializer.SerializeToNode(hashes),
            ["sig"] = Convert.ToBase64String(sig),
        };
        return node.ToJsonString(new System.Text.Json.JsonSerializerOptions { WriteIndented = true });
    }

    private static (int gen, bool posted, string error) Publish(State s)
    {
        var manifest = BuildManifest(s);
        File.WriteAllText(ManifestLocalPath(), manifest, new UTF8Encoding(false));
        try
        {
            using var client = new HttpClient { Timeout = TimeSpan.FromSeconds(20) };
            var content = new StringContent(manifest, Encoding.UTF8, "application/json");
            using var res = client.PostAsync(RevocationUrl, content).GetAwaiter().GetResult();
            if (!res.IsSuccessStatusCode) return (EffectiveManifestGen(s), false, "server answered " + (int)res.StatusCode);
            return (EffectiveManifestGen(s), true, "");
        }
        catch (Exception ex) { return (EffectiveManifestGen(s), false, ex.Message); }
    }

    public static (int gen, bool posted, string error) RestrictAll()
    {
        var s = LoadState();
        s.generation++;
        s.manifestGen = s.generation;
        SaveState(s);
        return Publish(s);
    }

    public static (int gen, bool posted, string error) ActivateAll()
    {
        var s = LoadState();
        s.manifestGen = 0;
        s.revokedHashes.Clear();
        SaveState(s);
        return Publish(s);
    }

    public static (int gen, bool posted, string error) RestrictOne(string rawKey)
    {
        var s = LoadState();
        var h = KeyHash(rawKey);
        if (!s.revokedHashes.Contains(h)) s.revokedHashes.Add(h);
        SaveState(s);
        return Publish(s);
    }
}

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        if (args.Length > 0) return Cli(args);
        ApplicationConfiguration.Initialize();
        Application.Run(new KeyGenForm());
        return 0;
    }

    private static (string mach, string label) MachAndLabel(List<string> args, int machIndex, string defaultLabel)
    {
        var mach = "*";
        var label = defaultLabel;
        if (args.Count > machIndex)
        {
            var a = args[machIndex].Trim();
            var low = a.ToLowerInvariant();
            if (low == "*" || low == "any")
            {
                if (args.Count > machIndex + 1) label = args[machIndex + 1];
            }
            else if (System.Text.RegularExpressions.Regex.IsMatch(low, "^[0-9a-f]{32}$"))
            {
                mach = low;
                if (args.Count > machIndex + 1) label = args[machIndex + 1];
            }
            else label = args[machIndex];
        }
        return (mach, label);
    }

    private static int Cli(string[] args)
    {
        var list = args.ToList();
        if (list[0] == "machineid") { Console.WriteLine(Mint.MachineHash()); return 0; }
        if (list[0] == "newkey")
        {
            var path = Mint.EcPath();
            if (File.Exists(path)) { Console.Error.WriteLine("EC key already exists at " + path); return 2; }
            using var ec = ECDsa.Create(ECCurve.NamedCurves.nistP256);
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            File.WriteAllText(path, Convert.ToBase64String(ec.ExportPkcs8PrivateKey()));
            Console.WriteLine("EC PRIVATE KEY SAVED (keep secret): " + path);
            Console.WriteLine("PUBLIC SPKI BASE64 (embed in both apps):");
            Console.WriteLine(Convert.ToBase64String(ec.ExportSubjectPublicKeyInfo()));
            return 0;
        }
        if (!File.Exists(Mint.EcPath()))
        {
            Console.Error.WriteLine("EC private key not found at " + Mint.EcPath() + ". Only selcouth's PC can mint keys.");
            return 2;
        }
        if (list[0] == "verify")
        {
            if (list.Count < 2) { Console.Error.WriteLine("Usage: verify <key>"); return 2; }
            var vKey = new string(list[1].Where(c => !char.IsWhiteSpace(c) && c != '-').ToArray());
            if (vKey.StartsWith("DS", StringComparison.OrdinalIgnoreCase)) vKey = vKey[2..];
            var parts = vKey.Split('.');
            if (parts.Length != 2) { Console.Error.WriteLine("malformed key"); return 1; }
            byte[] payload, sig;
            try { payload = Convert.FromBase64String(parts[0]); sig = Convert.FromBase64String(parts[1]); }
            catch { Console.Error.WriteLine("malformed key"); return 1; }
            if (payload.Length == 0 || payload[0] < 2 || payload[0] > 5)
            {
                Console.WriteLine("legacy RSA v1 key — verified by the apps, not this tool.");
                return 1;
            }
            using var ec = Mint.LoadEc();
            var ok = ec.VerifyData(payload, sig, HashAlgorithmName.SHA256);
            Console.WriteLine(ok ? "VALID (signature ok)" : "INVALID signature");
            return ok ? 0 : 1;
        }
        if (list[0] == "restrict-all")
        {
            var r = Mint.RestrictAll();
            Console.WriteLine(r.posted ? $"ALL KEYS RESTRICTED (generation {r.gen}). New keys work normally." : $"Restricted locally (generation {r.gen}) but upload failed: {r.error}.");
            return r.posted ? 0 : 1;
        }
        if (list[0] == "activate-all")
        {
            var r = Mint.ActivateAll();
            Console.WriteLine(r.posted ? "ALL KEYS ACTIVATED again." : $"Activated locally but upload failed: {r.error}.");
            return r.posted ? 0 : 1;
        }
        if (list[0] == "restrict")
        {
            if (list.Count < 2) { Console.Error.WriteLine("Usage: restrict <key>"); return 2; }
            var r = Mint.RestrictOne(list[1]);
            Console.WriteLine(r.posted ? $"That key is now restricted (generation {r.gen})." : $"Restricted locally but upload failed: {r.error}.");
            return r.posted ? 0 : 1;
        }
        if (list[0] == "premium")
        {
            if (list.Count < 2 || !int.TryParse(list[1], out var pDays)) { Console.Error.WriteLine("Usage: DragonStrapMacKeyGen premium <days> [label|machineHash]"); return 2; }
            var (pMach, pLabel) = MachAndLabel(list, 2, "premium");
            Console.WriteLine($"Dragon Strap PREMIUM key ({pLabel}, {(pDays == 0 ? "permanent" : pDays + "d")}, {(pMach == "*" ? "any PC/Mac" : "machine " + pMach)}):");
            Console.WriteLine(Mint.Grouped(Mint.MakePremiumKey(pDays, pMach)));
            return 0;
        }
        if (!int.TryParse(list[0], out var days))
        {
            Console.Error.WriteLine("Usage: DragonStrapMacKeyGen <days> [label|machineHash]   (0 = permanent)");
            Console.Error.WriteLine("       DragonStrapMacKeyGen premium <days> [label|machineHash]");
            return 2;
        }
        var (mach, label) = MachAndLabel(list, 1, "key");
        Console.WriteLine($"Dragon Strap license key ({label}, {(days == 0 ? "permanent" : days + "d")}, {(mach == "*" ? "any PC/Mac" : "machine " + mach)}):");
        Console.WriteLine(Mint.Grouped(Mint.MakeLicenseKey(days, mach)));
        return 0;
    }
}

internal sealed class KeyGenForm : Form
{
    private readonly NumericUpDown _days = new() { Minimum = -3650, Maximum = 36500, Value = 30, Width = 150, Height = 30 };
    private readonly CheckBox _permanent = new() { Text = "Permanent (never expires)", Checked = true, AutoSize = true };
    private readonly CheckBox _premium = new() { Text = "Premium key (unlocks Multi Instances)", AutoSize = true };
    private readonly TextBox _label = new() { Width = 420, Height = 28, Text = "mac" };
    private readonly TextBox _mach = new() { Width = 420, Height = 28 };
    private readonly TextBox _out = new() { Multiline = true, ReadOnly = true, Width = 640, Height = 110, WordWrap = true };
    private readonly Label _status = new() { AutoSize = false, Width = 640, Height = 44 };

    public KeyGenForm()
    {
        Text = "Dragon Strap Mac KeyGen — selcouth only";
        ClientSize = new Size(700, 610);
        MinimumSize = new Size(700, 610);
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = Color.FromArgb(14, 10, 22);
        ForeColor = Color.FromArgb(237, 230, 247);
        Font = new Font("Segoe UI", 11f);

        var title = new Label { Text = "Dragon Strap Mac KeyGen", Font = new Font("Segoe UI", 18f, FontStyle.Bold), ForeColor = Color.FromArgb(245, 239, 255), AutoSize = true, Location = new Point(24, 16) };
        var sub = new Label { Text = "Mints keys that activate on Mac + Windows. Leave machine hash blank for universal keys.", ForeColor = Color.FromArgb(154, 143, 179), AutoSize = true, Location = new Point(24, 52) };

        _premium.Location = new Point(24, 92);
        _permanent.Location = new Point(24, 130);
        _permanent.CheckedChanged += (_, _) => _days.Enabled = !_permanent.Checked;
        var daysLabel = new Label { Text = "Days until expiry:", ForeColor = Color.FromArgb(154, 143, 179), AutoSize = true, Location = new Point(24, 168) };
        _days.Location = new Point(24, 194);
        StyleBox(_days);
        var labelLabel = new Label { Text = "Label (your note):", ForeColor = Color.FromArgb(154, 143, 179), AutoSize = true, Location = new Point(210, 168) };
        _label.Location = new Point(210, 194);
        _label.BackColor = Color.FromArgb(30, 23, 48);
        _label.ForeColor = Color.FromArgb(237, 230, 247);
        _label.BorderStyle = BorderStyle.FixedSingle;
        var machLabel = new Label { Text = "Machine hash (blank = any Mac/PC; paste a Mac machineid to bind):", ForeColor = Color.FromArgb(154, 143, 179), AutoSize = true, Location = new Point(24, 238) };
        _mach.Location = new Point(24, 264);
        _mach.BackColor = Color.FromArgb(30, 23, 48);
        _mach.ForeColor = Color.FromArgb(237, 230, 247);
        _mach.BorderStyle = BorderStyle.FixedSingle;

        var gen = MakeButton("Generate key", 24, 312, 170);
        gen.Click += (_, _) => Generate(false);
        var genBoth = MakeButton("Generate license + premium", 206, 312, 230);
        genBoth.Click += (_, _) => Generate(true);
        var copy = MakeButton("Copy output", 448, 312, 140);
        copy.Click += (_, _) =>
        {
            if (_out.TextLength == 0) { SetStatus("Generate a key first.", false); return; }
            for (var a = 0; a < 6; a++)
            {
                try { Clipboard.SetText(_out.Text); SetStatus("Copied to clipboard.", true); return; }
                catch { System.Threading.Thread.Sleep(150); }
            }
            SetStatus("Clipboard busy — press Copy again in a second.", false);
        };
        var restrictAll = MakeButton("All Keys Restrict", 24, 368, 170);
        restrictAll.Click += (_, _) =>
        {
            if (MessageBox.Show("Restrict EVERY key issued so far? Existing keys stop working on next revocation fetch. Keys minted after this still work.", "All Keys Restrict", MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes) return;
            var r = Mint.RestrictAll();
            SetStatus(r.posted ? $"All existing keys restricted (generation {r.gen})." : $"Restricted locally (generation {r.gen}) but upload failed: {r.error}", r.posted);
        };
        var activateAll = MakeButton("Activate All Keys", 206, 368, 180);
        activateAll.Click += (_, _) =>
        {
            if (MessageBox.Show("Activate EVERY key again?", "Activate All Keys", MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
            var r = Mint.ActivateAll();
            SetStatus(r.posted ? "All keys activated again." : $"Activated locally but upload failed: {r.error}", r.posted);
        };

        _out.Location = new Point(24, 424);
        _out.BackColor = Color.FromArgb(11, 7, 20);
        _out.ForeColor = Color.FromArgb(214, 167, 255);
        _out.BorderStyle = BorderStyle.FixedSingle;
        _out.Font = new Font("Consolas", 11f);
        _status.Location = new Point(24, _out.Bottom + 8);

        Controls.AddRange(new Control[] { title, sub, _premium, _permanent, daysLabel, _days, labelLabel, _label, machLabel, _mach, gen, genBoth, copy, restrictAll, activateAll, _out, _status });

        SetStatus(File.Exists(Mint.EcPath()) ? "Ready. Blank machine hash = universal key (any Mac/PC)." : "Private key missing — this PC cannot mint keys. Copy dragonstrap-ec-private.pkcs8 into .ssh.", File.Exists(Mint.EcPath()));
    }

    private Button MakeButton(string text, int x, int y, int w)
    {
        var b = new Button { Text = text, Location = new Point(x, y), Width = w, Height = 38, FlatStyle = FlatStyle.Flat, BackColor = Color.FromArgb(124, 58, 237), ForeColor = Color.White };
        b.FlatAppearance.BorderSize = 0;
        return b;
    }

    private static void StyleBox(NumericUpDown box)
    {
        box.BackColor = Color.FromArgb(30, 23, 48);
        box.ForeColor = Color.FromArgb(237, 230, 247);
    }

    private void SetStatus(string text, bool ok)
    {
        _status.Text = text;
        _status.ForeColor = ok ? Color.FromArgb(74, 222, 128) : Color.FromArgb(248, 113, 113);
    }

    private void Generate(bool both)
    {
        try
        {
            var days = _permanent.Checked ? 0 : (int)_days.Value;
            var machText = _mach.Text.Trim().ToLowerInvariant();
            var mach = System.Text.RegularExpressions.Regex.IsMatch(machText, "^[0-9a-f]{32}$") ? machText : "*";
            var label = _label.Text.Trim();
            if (both)
            {
                var lic = Mint.Grouped(Mint.MakeLicenseKey(days, mach));
                var prem = Mint.Grouped(Mint.MakePremiumKey(days, mach));
                _out.Text = $"LICENSE ({label}, {(days == 0 ? "permanent" : days + "d")}, {(mach == "*" ? "any Mac/PC" : "bound " + mach)}):\r\n{lic}\r\n\r\nPREMIUM:\r\n{prem}";
            }
            else if (_premium.Checked)
            {
                _out.Text = Mint.Grouped(Mint.MakePremiumKey(days, mach));
            }
            else
            {
                _out.Text = Mint.Grouped(Mint.MakeLicenseKey(days, mach));
            }
            SetStatus($"Key made ({label}, {(days == 0 ? "permanent" : days + " days")}, {(mach == "*" ? "any Mac/PC" : "bound")}). Works on Mac app v1.19.9+.", true);
        }
        catch (Exception ex)
        {
            SetStatus("Failed: " + ex.Message, false);
        }
    }
}
