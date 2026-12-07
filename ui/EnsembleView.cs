// =============================================================================
// EnsembleView.cs - the Build > Ensemble page: the members of this Build's ensemble and the settings each changes
// =============================================================================
// To-do 1 (user 2026-12-04; the Claude Doc "lucasCore uncertainty plan"; src/ensemble.R). One card per member: its name, a line saying
// what it changes, and (opened with Show settings) every setting a member may change, each filled in with what this Build has. Changing
// a setting on the card makes it one of the member's changes; putting it back to the Build's value takes it out again. So a user sees
// every setting that is available while changing only one (user 2026-12-04, after a first layout of one line per changed setting whose
// notes did not line up). Columns have fixed widths; a setting's note is its tooltip and shows under the card's settings when the
// setting has the focus. Add this set fills in the members of a named set of defaults/ensemble/member-sets.csv (Forest stand age and cover is the
// first: forest type by stand age, and one change at a time to forest extent, resampling, site productivity and stocking), so an ensemble is put together one source of uncertainty at a time
// (user 2026-12-05).
// The sheet (lucasCore_EnsembleMember) holds only the changes, one row per member and setting (Member, Setting, Value); a member with
// no change yet is one row with no setting. The settings are defaults/ensemble/settings.csv, and their choices and ranges are read from
// package.xml, as src/ensemble.R reads them. tools/new-ensemble.R makes one Build scenario per member from the sheet, and checks the
// list in full before it makes any.
// =============================================================================
using System;
using System.Collections.Generic;
using System.Data;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Windows.Forms;
using SyncroSim.Core;

namespace lucasCoreUI
{
    public class EnsembleView : LucasView
    {
        protected override string SheetName { get { return "lucasCore_EnsembleMember"; } }

        private class Pick
        {
            public double Code; public string Name;
            public override string ToString() { return Name; }
        }

        private class Setting
        {
            public string Key, Label, Sheet, Column, Type, Page, Note, Requires, Group = "", DefaultWords = "", DefaultIf = "";
            public bool XmlDefault;   // (package.xml states the default, so the sheet holds the value; else a blank stands for it)
            public List<Pick> Choices = new List<Pick>();
            public double Min = double.NaN, Max = double.NaN, Default = double.NaN;
            public bool IsInteger;
            public bool IsList { get { return Type == "list"; } }
        }

        // a member's card: the controls ShowData refreshes in place
        private class Card
        {
            public string Member; public TextBox Name; public Label Summary; public Button Toggle; public Label Hint;
            public Dictionary<string, ComboBox> Picks = new Dictionary<string, ComboBox>();
            public Dictionary<string, TextBox> Numbers = new Dictionary<string, TextBox>();
            public Dictionary<string, Label> Marks = new Dictionary<string, Label>();
            public Dictionary<string, Label> Values = new Dictionary<string, Label>();
        }

        private const int W_LABEL = 290, W_VALUE = 330, W_MARK = 330;
        private readonly FlowLayoutPanel m_cards = new FlowLayoutPanel { AutoSize = true, WrapContents = false, FlowDirection = FlowDirection.TopDown, Margin = new Padding(0, 6, 0, 3) };
        private readonly Button m_add = new Button { Text = "Add a member", AutoSize = true, Margin = new Padding(3, 6, 3, 3) };
        private readonly Button m_standard = new Button { Text = "Add this set", AutoSize = true, Margin = new Padding(3, 6, 3, 3) };
        private readonly ComboBox m_sets = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 200, Margin = new Padding(18, 8, 3, 3) };
        private List<string[]> m_setRows = new List<string[]>();   // member-sets.csv: Set, Member, Setting, Value
        private readonly Label m_state = new Label { AutoSize = true, MaximumSize = new Size(900, 0), ForeColor = SystemColors.GrayText, Margin = new Padding(3, 6, 3, 3) };
        private readonly ToolTip m_tip = new ToolTip { AutoPopDelay = 30000 };
        private List<Setting> m_settings = new List<Setting>();
        private readonly List<Card> m_shownCards = new List<Card>();
        private readonly HashSet<string> m_open = new HashSet<string>();
        private string m_problem = "";
        private string m_shown = null;

        private static readonly CultureInfo INV = CultureInfo.InvariantCulture;
        private static IEnumerable<DataRow> Live(DataTable dt) { return dt.Rows.Cast<DataRow>().Where(r => r.RowState != DataRowState.Deleted); }
        private static string Cell(DataRow r, string c) { return r[c] == DBNull.Value ? "" : Convert.ToString(r[c]).Trim(); }
        private static double Number(object v) { return v == null || v == DBNull.Value ? double.NaN : Convert.ToDouble(v, INV); }
        private static string Plain(double v) { return v.ToString("0.############", INV); }
        private static Label Fixed(string text, int width, Color color) { return new Label { Text = text, AutoSize = false, Width = width, Height = 20, AutoEllipsis = true, ForeColor = color, TextAlign = ContentAlignment.MiddleLeft, Margin = new Padding(3, 3, 6, 3), Tag = Fit.Fixed }; }

        private List<DataRow> Rows() { return Sheet == null ? new List<DataRow>() : Live(Sheet.GetData()).ToList(); }
        private List<string> Members() { return Rows().Select(r => Cell(r, "Member")).Distinct().ToList(); }
        private List<DataRow> RowsOf(string member) { return Rows().Where(r => Cell(r, "Member") == member).ToList(); }

        public EnsembleView()
        {
            this.SuspendLayout();
            var c = Column();
            c.Controls.Add(Note("An ensemble is a set of Builds of this study area that each start the model a different, defensible way: another stand age map, forest type map, forest threshold or carbon method. Runs of every member then give each reported number a range from the starting conditions. Each member below is a copy of this Build with one or more settings changed. Show settings lists every setting a member may change, in groups, each filled in with the value the member will run with: the package default unless this Build or the member has another, and then it is in bold with the default named beside it. Change the ones the member should differ in and leave the rest. This Build is the central member: the first card holds its own values, and a change there is a change to this Build, the same as on the setting's own page. So one Build can be set up from this page alone; the other pages say more about each setting."));
            c.Controls.Add(Note("A set is a group of members for one source of uncertainty. Forest stand age and cover has twelve members on a Build with the package defaults: every pairing of the three forest type maps with the two stand age maps, with ages not matched to FIA plots; the NASA CMS age map with matching; and one change at a time to forest extent, the tree canopy threshold, land cover resampling, site productivity and stocking. Climate sensitivity has eight: seven switch effects off or change the CO2 level, to show how large each effect is (growth responses off, decomposition response off, both off, no climate effects at all, and CO2 off, low and high), and one has growth by Miami NPP in place of the tree-ring, RAP and temperature responses. Its off members are not alternatives to pool with the others. Choose a set and Add this set: it adds the members this Build does not already have, with every other setting as this Build has it. The page only holds the list. The member Builds are made from it by tools/new-ensemble.R. A member Build copies every stage its change does not reach from this Build's result, so run this Build first."));
            var r = Row(); r.Controls.Add(m_add); r.Controls.Add(m_sets); r.Controls.Add(m_standard); c.Controls.Add(r);
            c.Controls.Add(m_cards);
            c.Controls.Add(m_state);
            AddGroup(Group("Ensemble members", c));
            EndGroups();
            m_add.Click += (s, e) => AddMember();
            m_standard.Click += (s, e) => AddStandard();
            this.ResumeLayout(false);
        }

        public override void LoadDataFeed(DataFeed dataFeed)
        {
            base.LoadDataFeed(dataFeed);
            LoadSettings(); LoadSets();
            RefreshControls();
        }

        // ---- the catalogue: defaults/ensemble/settings.csv, with each setting's choices or range from package.xml -------------------
        private void LoadSettings()
        {
            m_settings = new List<Setting>(); m_problem = "";
            try
            {
                List<string[]> csv = Defaults.ReadCsv(Defaults.PackageFile("defaults", "ensemble", "settings.csv"));
                string xml = File.ReadAllText(Defaults.PackageFile("package.xml"));
                string[] head = csv[0]; Func<string[], string, string> at = (row, name) => { int i = Array.IndexOf(head, name); return i < 0 || i >= row.Length ? "" : row[i].Trim(); };
                foreach (string[] row in csv.Skip(1))
                {
                    if (row.Length == 0 || at(row, "Key").Length == 0) continue;
                    var st = new Setting { Key = at(row, "Key"), Label = at(row, "Label"), Sheet = at(row, "Sheet"), Column = at(row, "Column"), Type = at(row, "Type"), Page = at(row, "Page"), Note = at(row, "Note"), Requires = at(row, "Requires"), Group = at(row, "Group") };
                    string col = ColumnTag(xml, st.Sheet, st.Column);
                    if (col == null) { m_problem = st.Sheet + " > " + st.Column + " is not in package.xml"; continue; }
                    st.IsInteger = Attr(col, "dataType") == "Integer";
                    double d; if (double.TryParse(Attr(col, "defaultValue"), NumberStyles.Float, INV, out d)) { st.Default = d; st.XmlDefault = true; }
                    st.DefaultIf = at(row, "DefaultIf");
                    // the catalogue's Default: the value a blank stands for where package.xml states none (75, 100), or words for a
                    // setting whose default is to be off (none)
                    string dv = at(row, "Default");
                    if (dv.Length > 0) { if (double.TryParse(dv, NumberStyles.Float, INV, out d)) st.Default = d; else st.DefaultWords = dv; }
                    if (st.IsList)
                    {
                        foreach (string p in Attr(col, "formula1").Split('|'))
                        {
                            int k = p.IndexOf(':'); double code;
                            if (k > 0 && double.TryParse(p.Substring(0, k), NumberStyles.Float, INV, out code)) st.Choices.Add(new Pick { Code = code, Name = p.Substring(k + 1) });
                        }
                        string only = at(row, "Choices");
                        if (only.Length > 0)
                        {
                            List<double> keep = only.Split('|').Select(v => double.Parse(v, INV)).ToList();
                            st.Choices = keep.Select(v => st.Choices.FirstOrDefault(p => p.Code == v)).Where(p => p != null).ToList();
                        }
                    }
                    else
                    {
                        double.TryParse(Attr(col, "formula1"), NumberStyles.Float, INV, out st.Min);
                        double.TryParse(Attr(col, "formula2"), NumberStyles.Float, INV, out st.Max);
                    }
                    // a list whose default is a blank said in words (CO2 fertilization: each Projection Climate scenario's own choice): the blank is its first choice
                    if (st.IsList && double.IsNaN(st.Default) && st.DefaultWords.Length > 0 && st.DefaultIf.Length == 0) st.Choices.Insert(0, new Pick { Code = double.NaN, Name = st.DefaultWords });
                    m_settings.Add(st);
                }
            }
            catch (Exception ex) { m_problem = ex.Message; }
        }

        // the <column> tag of a sheet's definition in package.xml (the definition has a displayName; a feed or transformer names the sheet without one)
        private static string ColumnTag(string xml, string sheet, string column)
        {
            Match s = Regex.Match(xml, "<dataSheet name=\"" + Regex.Escape(sheet) + "\"[^>]*displayName=");
            if (!s.Success) return null;
            int end = xml.IndexOf("</dataSheet>", s.Index, StringComparison.Ordinal); if (end < 0) return null;
            Match c = Regex.Match(xml.Substring(s.Index, end - s.Index), "<column name=\"" + Regex.Escape(column) + "\"[^>]*>");
            return c.Success ? c.Value : null;
        }
        private static string Attr(string tag, string name)
        {
            Match m = Regex.Match(tag, "\\s" + name + "\\s*=\\s*\"([^\"]*)\"");
            return m.Success ? System.Net.WebUtility.HtmlDecode(m.Groups[1].Value) : "";
        }

        private Setting Find(string key) { return m_settings.FirstOrDefault(s => s.Key == key); }
        private static string Words(Setting s, double v)
        {
            if (double.IsNaN(v)) return s.DefaultWords.Length > 0 ? s.DefaultWords : "none";
            if (!s.IsList) return Plain(v);
            Pick p = s.Choices.FirstOrDefault(q => q.Code == v); return p == null ? Plain(v) : p.Name;
        }

        // the sheet this Build runs with for a setting: its own when that holds a row, else the first dependency's that does (the Carbon
        // Method of a Carbon Assumptions scenario), as SyncroSim merges them and tools/new-ensemble.R reads them. from = that dependency
        private DataSheet SourceSheet(Setting s, out Scenario from)
        {
            from = null; if (this.Scenario == null) return null;
            DataSheet own = this.Scenario.GetDataSheet("lucasCore_" + s.Sheet);
            if (own != null && own.HasData()) return own;
            try
            {
                if (!this.Scenario.IsResult) foreach (Scenario d in this.Scenario.Dependencies) { DataSheet x = d.GetDataSheet("lucasCore_" + s.Sheet); if (x != null && x.HasData()) { from = d; return x; } }
            }
            catch (Exception) { from = null; }
            return own;
        }
        // what this Build has for a setting: its own row of the setting's sheet, else a dependency's, else the package default (NaN when that is not a fixed value)
        private double BuildValue(Setting s)
        {
            try
            {
                Scenario from; DataSheet ds = SourceSheet(s, out from);
                if (ds != null && ds.HasData()) { DataRow r = ds.GetDataRow(); if (r != null && r[s.Column] != DBNull.Value) return Number(r[s.Column]); }
            }
            catch (Exception) { }
            return s.Default;
        }
        // what a member has for a setting: its own change, else what the Build has
        private double MemberValue(string member, Setting s, out bool changed)
        {
            DataRow r = RowsOf(member).FirstOrDefault(o => Cell(o, "Setting") == s.Key);
            changed = r != null && r["Value"] != DBNull.Value;
            return changed ? Number(r["Value"]) : BuildValue(s);
        }

        // ---- changes to the sheet -----------------------------------------------------------------------------------------------------
        // a member's value for a setting: a change when it differs from the Build's, no change (its row taken out) when it is the Build's
        // or blank. A member keeps at least one row, with no setting, so it stays on the page while it changes nothing.
        private void SetValue(string member, Setting st, double v)
        {
            List<DataRow> mine = RowsOf(member); DataRow row = mine.FirstOrDefault(o => Cell(o, "Setting") == st.Key);
            double build = BuildValue(st); bool same = double.IsNaN(v) || (!double.IsNaN(build) && build == v);
            if (same)
            {
                if (row == null) return;
                if (mine.Count > 1) Sheet.DeleteRows(new[] { row });
                else { Sheet.BeginModifyRows(); row["Setting"] = DBNull.Value; row["Value"] = DBNull.Value; Sheet.EndModifyRows(); }
                return;
            }
            if (row == null) row = mine.FirstOrDefault(o => Cell(o, "Setting").Length == 0);
            if (row != null) { Sheet.BeginModifyRows(); row["Setting"] = st.Key; row["Value"] = v; Sheet.EndModifyRows(); return; }
            AddRow(member, st.Key, v);
        }
        private void AddRow(string member, string key, double v)
        {
            DataSheet ds = Sheet; DataTable dt = ds.GetData();
            ds.BeginAddRows(); DataRow nr = dt.NewRow(); nr["Member"] = member; nr["Setting"] = key == null ? (object)DBNull.Value : key; nr["Value"] = double.IsNaN(v) ? (object)DBNull.Value : v; dt.Rows.Add(nr); ds.EndAddRows();
        }
        private void AddMember()
        {
            HashSet<string> names = new HashSet<string>(Members(), StringComparer.OrdinalIgnoreCase);
            int n = names.Count + 1; while (names.Contains("Member " + n)) n++;
            AddRow("Member " + n, null, double.NaN); m_open.Add("Member " + n); RefreshControls();
        }
        // defaults/ensemble/member-sets.csv (Set, Member, Setting, Value): the sets offered, in the order of the file
        private void LoadSets()
        {
            m_setRows = new List<string[]>(); m_sets.Items.Clear();
            try
            {
                List<string[]> all = Defaults.ReadCsv(Defaults.PackageFile("defaults", "ensemble", "member-sets.csv"));
                m_setRows = all.Skip(1).Where(r => r.Length >= 4 && r[0].Trim().Length > 0 && r[1].Trim().Length > 0).ToList();
                foreach (string name in m_setRows.Select(r => r[0].Trim()).Distinct()) m_sets.Items.Add(name);
                if (m_sets.Items.Count > 0) m_sets.SelectedIndex = 0;
            }
            catch (Exception ex) { m_note = "The member sets could not be read (defaults/ensemble/member-sets.csv): " + ex.Message; }
        }
        // the chosen set: its members this list does not have, each with the lines that differ from this Build
        private void AddStandard()
        {
            string set = m_sets.SelectedItem as string; if (set == null) return;
            try
            {
                List<string[]> csv = m_setRows.Where(r => r[0].Trim() == set).Select(r => r.Skip(1).ToArray()).ToList();
                HashSet<string> have = new HashSet<string>(Members(), StringComparer.OrdinalIgnoreCase); int added = 0;
                bool was = Refreshing; Refreshing = true;   // (one refresh after the last row, not one a row)
                try
                {
                    foreach (var g in csv.GroupBy(r => r[0].Trim()))
                    {
                        if (have.Contains(g.Key)) continue; bool any = false;
                        foreach (string[] r in g)
                        {
                            Setting st = Find(r[1].Trim()); double v; if (st == null || !double.TryParse(r[2], NumberStyles.Float, INV, out v)) continue;
                            double build = BuildValue(st); if (!double.IsNaN(build) && build == v) continue;
                            AddRow(g.Key, st.Key, v); any = true;
                        }
                        if (any) added++;
                    }
                }
                finally { Refreshing = was; }
                m_note = added == 0 ? "The members of the " + set + " set are already in the list." : string.Format("{0} member{1} of the {2} set added. Remove the ones that are not credible for this study area, and change any value.", added, added == 1 ? "" : "s", set);
            }
            catch (Exception ex) { m_note = "The " + set + " set could not be added: " + ex.Message; }
            RefreshControls();
        }
        private string m_note = "";
        private void Rename(string was, string now)
        {
            now = now.Trim().Replace("\"", "'").Replace("[", "(").Replace("]", ")");   // (a member's name becomes part of a scenario name)
            if (now.Length == 0 || now == was) return;
            if (Members().Any(m => string.Equals(m, now, StringComparison.OrdinalIgnoreCase) && m != was)) { m_note = "Another member is already named " + now + "."; return; }
            Sheet.BeginModifyRows(); foreach (DataRow r in RowsOf(was)) r["Member"] = now; Sheet.EndModifyRows();
            if (m_open.Remove(was)) m_open.Add(now);
        }

        private const string BUILD = "\u0001this Build";   // (the key of the Build's own card among the opened cards)
        private TableLayoutPanel Body()
        {
            var body = new TableLayoutPanel { AutoSize = true, ColumnCount = 3, Margin = new Padding(32, 0, 0, 6) };
            body.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, W_LABEL)); body.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, W_VALUE)); body.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, W_MARK));
            return body;
        }
        // the settings in their groups, in the order of the catalogue: a heading row before the first setting of each group
        private void Grouped(TableLayoutPanel body, Action<Setting, int> row)
        {
            string group = null;
            foreach (Setting st in m_settings)
            {
                if (st.Group != group && st.Group.Length > 0)
                {
                    int h = body.RowCount; body.RowCount = h + 1; body.RowStyles.Add(new RowStyle(SizeType.AutoSize));
                    var head = new Label { Text = st.Group, AutoSize = true, Font = new Font(this.Font, FontStyle.Bold), ForeColor = SystemColors.HotTrack, Margin = new Padding(3, h == 0 ? 4 : 12, 3, 2), Tag = Fit.Fixed };
                    body.Controls.Add(head, 0, h); body.SetColumnSpan(head, 3);
                }
                group = st.Group;
                int i = body.RowCount; body.RowCount = i + 1; body.RowStyles.Add(new RowStyle(SizeType.AutoSize)); row(st, i);
            }
        }
        private Label SettingLabel(Setting st) { Label lab = Fixed(st.Label, W_LABEL - 9, SystemColors.ControlText); lab.Padding = new Padding(10, 0, 0, 0); return lab; }
        private static string Range(Setting st)
        {
            return string.Format("{0} to {1}; {2}", Plain(st.Min), Plain(st.Max), double.IsNaN(st.Default) ? "blank = " + Words(st, double.NaN) : "default " + Plain(st.Default));
        }

        // one setting's row on a card: its label, a list or number box that calls set with the value chosen (NaN = blank), and the mark
        private void SettingRow(TableLayoutPanel body, int i, Card card, Setting st, string tip, Action<double> set)
        {
            Action hint = () => { if (card.Hint != null) card.Hint.Text = st.Label + ": " + tip; };
            Label lab = SettingLabel(st); m_tip.SetToolTip(lab, tip); lab.Click += (s, e) => hint();
            Control value;
            if (st.IsList)
            {
                ComboBox pick = List(W_VALUE - 15); foreach (Pick p in st.Choices) pick.Items.Add(p);
                pick.SelectionChangeCommitted += (s, e) => { var it = pick.SelectedItem as Pick; if (it != null) set(it.Code); RefreshControls(); };
                pick.Enter += (s, e) => hint();
                m_tip.SetToolTip(pick, tip); card.Picks[st.Key] = pick; value = pick;
            }
            else
            {
                TextBox num = Box(70);
                num.Validated += (s, e) =>
                {
                    if (Refreshing) return; string t = num.Text.Trim(); double d;
                    if (t.Length == 0) set(double.NaN);
                    else if (double.TryParse(t, NumberStyles.Float, CultureInfo.CurrentCulture, out d) && d >= st.Min && d <= st.Max && (!st.IsInteger || d == Math.Floor(d))) set(d);
                    else m_note = string.Format("{0} must be {1}from {2} to {3}; the entry was put back.", st.Label, st.IsInteger ? "a whole number " : "", Plain(st.Min), Plain(st.Max));
                    RefreshControls();
                };
                num.Enter += (s, e) => hint();
                m_tip.SetToolTip(num, tip); card.Numbers[st.Key] = num;
                var f = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0) };
                f.Controls.Add(num); f.Controls.Add(new Label { Text = Range(st), AutoSize = true, ForeColor = SystemColors.GrayText, Margin = new Padding(0, 7, 3, 3), Tag = Fit.Fixed });
                value = f;
            }
            Label mark = Fixed("", W_MARK - 9, SystemColors.GrayText); card.Marks[st.Key] = mark;
            body.Controls.Add(lab, 0, i); body.Controls.Add(value, 1, i); body.Controls.Add(mark, 2, i);
        }

        // the default a blank stands for: the setting's own, or for one that follows another setting (soil carbon follows the carbon
        // method), the one that goes with the other's value here ("DeadOrganicMatterModel=3:2|1" = 2 when that is 3, else 1)
        private double DefaultOf(Setting st, Func<Setting, double> valueOf)
        {
            if (st.DefaultIf.Length == 0) return st.Default;
            try
            {
                string[] a = st.DefaultIf.Split(':'), k = a[0].Split('='), w = a[1].Split('|'); Setting other = Find(k[0].Trim());
                double ov = other == null ? double.NaN : valueOf(other); if (double.IsNaN(ov) && other != null) ov = other.Default;
                return double.Parse(ov == double.Parse(k[1], INV) ? w[0] : w[1], INV);
            }
            catch (Exception) { return st.Default; }
        }
        private static bool Off(double v, double dflt) { return double.IsNaN(v) ? false : double.IsNaN(dflt) || v != dflt; }
        private void ShowValue(Card card, Setting st, double v, double dflt)
        {
            ComboBox pick; TextBox num; double shown = double.IsNaN(v) ? dflt : v; FontStyle fs = Off(v, dflt) ? FontStyle.Bold : FontStyle.Regular;
            if (card.Picks.TryGetValue(st.Key, out pick)) { pick.SelectedItem = st.Choices.FirstOrDefault(p => p.Code == shown || (double.IsNaN(p.Code) && double.IsNaN(shown))); pick.Font = new Font(this.Font, fs); }
            if (card.Numbers.TryGetValue(st.Key, out num)) { if (!num.Focused) num.Text = double.IsNaN(shown) ? "" : shown.ToString("0.############", CultureInfo.CurrentCulture); num.Font = new Font(this.Font, fs); }
        }

        // a value of this Build, written to the sheet of the page it belongs to (as the Carbon Method page's Fill writes other pages'
        // sheets). A number put back to the value a blank stands for is written blank, as its own page writes it.
        private void SetBuild(Setting st, double v)
        {
            try
            {
                DataSheet ds = this.Scenario == null ? null : this.Scenario.GetDataSheet("lucasCore_" + st.Sheet);
                if (ds == null) { m_note = st.Label + " could not be set: this library has no " + st.Sheet + " sheet (update the library)."; return; }
                object val = double.IsNaN(v) || (!st.IsList && !st.XmlDefault && !double.IsNaN(st.Default) && v == st.Default) ? (object)DBNull.Value : st.IsInteger ? (object)Convert.ToInt32(v) : v;
                // a sheet this Build takes from a dependency: the Build's own row would replace the whole of it, so the dependency's row is
                // copied here first and the change made to the copy (as tools/new-ensemble.R does for a member). The dependency is not touched
                Scenario from; DataSheet src = SourceSheet(st, out from);
                if (from != null)
                {
                    DataRow r = src.GetDataRow(); DataTable mine = ds.GetData();
                    if (r != null) foreach (DataColumn c in r.Table.Columns)
                    {
                        string n = c.ColumnName;
                        if (n == st.Column || n == "ScenarioId" || n == "ProjectId" || n == st.Sheet + "Id" || r[c] == DBNull.Value || !mine.Columns.Contains(n)) continue;
                        Write(ds, n, r[c]);
                    }
                    m_note = string.Format("{0}: this Build took its {1} page from the scenario \"{2}\" it depends on. It now has its own copy of that page with this change; \"{2}\" is unchanged, and a later change to that page there no longer reaches this Build.", st.Label, st.Page, from.Name);
                }
                Write(ds, st.Column, val);
                if (st.Key == "DeadOrganicMatterModel") m_note = "The carbon method changed. If the Carbon Assumptions pages were filled with the other method's rows, press Fill on the Carbon Method page.";
            }
            catch (Exception ex) { m_note = st.Label + " could not be set: " + ex.Message; }
        }

        // this Build's own values: the central member, and what every member starts from. Set here or on their own pages
        private Card m_buildCard;
        private void BuildCard()
        {
            var card = new Card { Member = BUILD }; m_buildCard = card;
            var box = new TableLayoutPanel { AutoSize = true, ColumnCount = 1, Margin = new Padding(0, 0, 0, 8), Padding = new Padding(0) };
            var head = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0) };
            var name = new Label { Text = "This Build (the central member)", AutoSize = false, Width = 262, Height = 24, TextAlign = ContentAlignment.MiddleLeft, Font = new Font(this.Font, FontStyle.Bold), Margin = new Padding(6, 3, 3, 3), Tag = Fit.Fixed };
            card.Toggle = new Button { AutoSize = false, Width = 110, Height = 24, FlatStyle = FlatStyle.Flat, Margin = new Padding(3, 3, 9, 3) };
            card.Toggle.Click += (s, e) => { if (!m_open.Remove(BUILD)) m_open.Add(BUILD); RefreshControls(); };
            card.Summary = Fixed("", W_VALUE + W_MARK - 60, SystemColors.GrayText);
            head.Controls.Add(name); head.Controls.Add(card.Toggle); head.Controls.Add(card.Summary); box.Controls.Add(head);
            if (m_open.Contains(BUILD))
            {
                var body = Body();
                card.Hint = new Label { AutoSize = true, MaximumSize = new Size(W_LABEL + W_VALUE + W_MARK - 20, 0), ForeColor = SystemColors.GrayText, Margin = new Padding(35, 0, 3, 8), Tag = Fit.Fixed, Text = "A change here is a change to this Build, the same as on the setting's own page, which says more about it. Click a setting to read what it means." };
                Grouped(body, (st, i) => SettingRow(body, i, card, st, st.Note + " The " + st.Page + " page says more.", v => SetBuild(st, v)));
                box.Controls.Add(body); box.Controls.Add(card.Hint);
            }
            m_cards.Controls.Add(box);
        }

        // ---- the cards: rebuilt when the members or the opened cards change, refreshed in place otherwise ---------------------------
        private void Build(List<string> members)
        {
            m_cards.SuspendLayout(); m_cards.Controls.Clear(); m_shownCards.Clear(); m_buildCard = null;
            if (m_settings.Count > 0) BuildCard();
            foreach (string member in members)
            {
                string m = member; var card = new Card { Member = m };
                var box = new TableLayoutPanel { AutoSize = true, ColumnCount = 1, CellBorderStyle = TableLayoutPanelCellBorderStyle.None, Margin = new Padding(0, 0, 0, 2), Padding = new Padding(0) };
                var head = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0) };
                var rm = new Button { Text = "✕", Width = 26, Height = 24, FlatStyle = FlatStyle.Flat, ForeColor = Color.Firebrick, Margin = new Padding(3, 3, 3, 3) };
                m_tip.SetToolTip(rm, "Remove this member");
                rm.Click += (s, e) => { Sheet.DeleteRows(RowsOf(m).ToArray()); m_open.Remove(m); RefreshControls(); };
                card.Name = Box(230); card.Name.TextAlign = HorizontalAlignment.Left; card.Name.Font = new Font(this.Font, FontStyle.Bold);
                card.Name.Validated += (s, e) => { if (Refreshing) return; Rename(m, card.Name.Text); RefreshControls(); };
                card.Toggle = new Button { AutoSize = false, Width = 110, Height = 24, FlatStyle = FlatStyle.Flat, Margin = new Padding(3, 3, 9, 3) };
                card.Toggle.Click += (s, e) => { if (!m_open.Remove(m)) m_open.Add(m); RefreshControls(); };
                card.Summary = Fixed("", W_VALUE + W_MARK - 60, SystemColors.GrayText);
                head.Controls.Add(rm); head.Controls.Add(card.Name); head.Controls.Add(card.Toggle); head.Controls.Add(card.Summary);
                box.Controls.Add(head);
                if (m_open.Contains(m))
                {
                    var body = Body();
                    card.Hint = new Label { AutoSize = true, MaximumSize = new Size(W_LABEL + W_VALUE + W_MARK - 20, 0), ForeColor = SystemColors.GrayText, Margin = new Padding(3, 4, 3, 3), Tag = Fit.Fixed, Text = "Click a setting to read what it means here; hover for the same note." };
                    Grouped(body, (st, i) => SettingRow(body, i, card, st, st.Note + " Set for the Build on the " + st.Page + " page.", v => SetValue(m, st, v)));
                    box.Controls.Add(body); box.Controls.Add(card.Hint); card.Hint.Margin = new Padding(35, 0, 3, 8);
                }
                m_cards.Controls.Add(box); m_shownCards.Add(card);
            }
            m_cards.ResumeLayout(true);
        }

        protected override void ShowData()
        {
            List<string> members = Members();
            string sig = string.Join("|", members) + "#" + string.Join("|", members.Where(m => m_open.Contains(m))) + "#" + m_settings.Count + "#" + m_open.Contains(BUILD);
            if (sig != m_shown) { Build(members); m_shown = sig; }
            var problems = new List<string>(); var seen = new Dictionary<string, string>();
            if (m_buildCard != null && m_settings.Count > 0)
            {
                m_buildCard.Toggle.Text = m_open.Contains(BUILD) ? "Hide settings" : "Show settings";
                var offs = new List<string>();
                foreach (Setting st in m_settings)
                {
                    double b = BuildValue(st), d = DefaultOf(st, BuildValue); bool o = Off(b, d); if (o) offs.Add(st.Label + " = " + Words(st, b));
                    Label mk; ShowValue(m_buildCard, st, b, d);
                    if (m_buildCard.Marks.TryGetValue(st.Key, out mk)) { Scenario from; SourceSheet(st, out from);
                        mk.Text = (o ? "package default: " + Words(st, d) + "; " : "") + (from == null ? "also on the " + st.Page + " page" : "from the scenario \"" + from.Name + "\" this Build depends on (its " + st.Page + " page)"); m_tip.SetToolTip(mk, mk.Text); }
                }
                m_buildCard.Summary.Text = offs.Count == 0 ? "every setting at the package default" : "off the package default: " + string.Join("; ", offs);
                m_tip.SetToolTip(m_buildCard.Summary, m_buildCard.Summary.Text);
            }
            foreach (Card card in m_shownCards)
            {
                string m = card.Member; List<DataRow> mine = RowsOf(m).Where(r => Cell(r, "Setting").Length > 0).ToList();
                if (!card.Name.Focused) card.Name.Text = m;
                card.Toggle.Text = m_open.Contains(m) ? "Hide settings" : "Show settings";
                var parts = new List<string>(); var keyParts = new List<string>();
                foreach (DataRow r in mine)
                {
                    Setting st = Find(Cell(r, "Setting")); double v = Number(r["Value"]);
                    if (st == null) { problems.Add(m + " has a setting this version of the package does not list (" + Cell(r, "Setting") + ")"); continue; }
                    if (double.IsNaN(v)) continue;
                    parts.Add(st.Label + " = " + Words(st, v)); keyParts.Add(st.Key + "=" + Plain(v));
                    // a setting that acts only beside another: the other must hold in the member (its own change, else the Build's value)
                    if (st.Requires.Length > 0 && st.Requires.Contains("="))
                    {
                        string[] q = st.Requires.Split('='); Setting other = Find(q[0].Trim()); double need; bool ch;
                        if (other != null && double.TryParse(q[1], NumberStyles.Float, INV, out need) && MemberValue(m, other, out ch) != need)
                            problems.Add(m + ": " + st.Label + " acts only when " + other.Label + " is \"" + Words(other, need) + "\"; set that on the member too");
                    }
                }
                card.Summary.Text = parts.Count == 0 ? "changes nothing yet: Show settings, then change one" : "changes " + string.Join("; ", parts);
                card.Summary.ForeColor = parts.Count == 0 ? Color.Firebrick : SystemColors.GrayText; m_tip.SetToolTip(card.Summary, card.Summary.Text);
                if (parts.Count == 0) problems.Add(m + " changes nothing yet");
                else { string k = string.Join("|", keyParts.OrderBy(x => x)); if (seen.ContainsKey(k)) problems.Add(seen[k] + " and " + m + " make the same changes"); else seen[k] = m; }
                foreach (Setting st in m_settings)
                {
                    bool changed; double v = MemberValue(m, st, out changed); double build = BuildValue(st);
                    Label mark;
                    // bold = off the package default, whether the member changed it or this Build has it so
                    double dm = DefaultOf(st, o => { bool c; return MemberValue(m, o, out c); }), db = DefaultOf(st, BuildValue);
                    bool off = Off(v, dm); ShowValue(card, st, v, dm);
                    if (card.Marks.TryGetValue(st.Key, out mark))
                    {
                        string dflt = "package default: " + Words(st, dm);
                        mark.Text = changed ? "this member's change; this Build has " + Words(st, double.IsNaN(build) ? db : build) + (Off(build, db) ? "; " + dflt : "")
                                  : off ? "from this Build; " + dflt : "";
                        mark.ForeColor = changed ? Color.RoyalBlue : SystemColors.GrayText; m_tip.SetToolTip(mark, mark.Text);
                    }
                }
            }
            m_add.Enabled = m_settings.Count > 0; m_standard.Enabled = m_sets.Enabled = m_settings.Count > 0 && m_sets.Items.Count > 0;
            bool bad = problems.Count > 0 || (m_settings.Count == 0 && m_problem.Length > 0);
            m_state.ForeColor = bad ? Color.Firebrick : SystemColors.GrayText;
            string say = m_settings.Count == 0 ? "The page could not read the list of settings (defaults/ensemble/settings.csv): " + m_problem
                : members.Count == 0 ? "No members yet. Add this set gives the members of the chosen set; Add a member starts one of your own. The uncertainty plan asks for 10 to 20 Builds."
                : problems.Count > 0 ? "To fix before the member Builds are made: " + string.Join("; ", problems.Distinct().Take(4)) + (problems.Distinct().Count() > 4 ? "; and more." : ".")
                : string.Format("{0} member{1}, with this Build {2} Builds in the ensemble. Save, then make the member Builds: Rscript tools/new-ensemble.R <library> --build={3} (add --dry-run to see the list checked first).",
                                members.Count, members.Count == 1 ? "" : "s", members.Count + 1, this.Scenario == null ? "<this Build's id>" : this.Scenario.Id.ToString());
            m_state.Text = m_note.Length > 0 ? m_note + " " + say : say; m_note = "";
        }
    }
}
