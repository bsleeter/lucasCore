// =============================================================================
// EnsembleView.cs - the Build > Ensemble page: the members of this Build's ensemble and the setting each changes
// =============================================================================
// To-do 1 (user 2026-12-04; the Claude Doc "lucasCore uncertainty plan"; src/ensemble.R). Multi-row sheet lucasCore_EnsembleMember, one line
// per setting a member changes: a remove button, the member's name, the setting (a drop-down of defaults/ensemble/settings.csv, in the
// words of the page each setting is on), its value (a drop-down of the setting's choices, or a number box with its range) and what this
// Build itself has there. "+ setting" on a line adds another setting to that member, for a member that combines two. The choices and
// ranges are read from package.xml, as src/ensemble.R reads them, so the page, the tool and the stages agree. No stage reads the sheet:
// tools/new-ensemble.R makes one Build scenario per member from it, and checks the list in full before it makes any.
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
            public string Key, Label, Sheet, Column, Type, Page, Note, Requires;
            public List<Pick> Choices = new List<Pick>();
            public double Min = double.NaN, Max = double.NaN, Default = double.NaN;
            public bool IsInteger;
            public bool IsList { get { return Type == "list"; } }
            public override string ToString() { return Label; }
        }

        private readonly TableLayoutPanel m_table = new TableLayoutPanel { AutoSize = true, ColumnCount = 6, Margin = new Padding(0, 6, 0, 3) };
        private readonly Button m_add = new Button { Text = "Add a member", AutoSize = true, Margin = new Padding(3, 6, 3, 3) };
        private readonly Label m_state = new Label { AutoSize = true, MaximumSize = new Size(640, 0), ForeColor = SystemColors.GrayText, Margin = new Padding(3, 6, 3, 3) };
        private readonly ToolTip m_tip = new ToolTip();
        private List<Setting> m_settings = new List<Setting>();
        private string m_problem = "";
        private string m_shown = null;

        private static readonly CultureInfo INV = CultureInfo.InvariantCulture;
        private static IEnumerable<DataRow> Live(DataTable dt) { return dt.Rows.Cast<DataRow>().Where(r => r.RowState != DataRowState.Deleted); }
        private static string Cell(DataRow r, string c) { return r[c] == DBNull.Value ? "" : Convert.ToString(r[c]).Trim(); }
        private static double Number(object v) { return v == null || v == DBNull.Value ? double.NaN : Convert.ToDouble(v, INV); }
        private static string Plain(double v) { return v.ToString("0.############", INV); }

        // the sheet's lines, a member's lines together, members in the order the sheet first names them
        private List<DataRow> Rows()
        {
            if (Sheet == null) return new List<DataRow>();
            List<DataRow> all = Live(Sheet.GetData()).ToList();
            List<string> order = all.Select(r => Cell(r, "Member")).Distinct().ToList();
            return all.OrderBy(r => order.IndexOf(Cell(r, "Member"))).ToList();
        }

        public EnsembleView()
        {
            this.SuspendLayout();
            var c = Column();
            c.Controls.Add(Note("An ensemble is a set of Builds of this study area that each start the model a different, defensible way: another stand age map, forest type map, forest threshold or carbon method. Runs of every member then give each reported number a range from the starting conditions. List the members here, each with the setting it changes from this Build. A member that combines two settings has two lines with the same name. This Build is the central member; it is not listed."));
            c.Controls.Add(Note("The page only holds the list. The member Builds are made from it by tools/new-ensemble.R, which copies this Build once per member, changes the member's settings and leaves everything else as it is here. A member Build copies every stage its change does not reach from this Build's result, so run this Build first."));
            for (int k = 0; k < 6; k++) m_table.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            c.Controls.Add(m_table);
            var r = Row(); r.Controls.Add(m_add); c.Controls.Add(r);
            c.Controls.Add(m_state);
            AddGroup(Group("Ensemble members", c));
            EndGroups();
            m_add.Click += (s, e) => AddLine(null);
            this.ResumeLayout(false);
        }

        public override void LoadDataFeed(DataFeed dataFeed)
        {
            base.LoadDataFeed(dataFeed);
            LoadSettings();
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
                    var st = new Setting { Key = at(row, "Key"), Label = at(row, "Label"), Sheet = at(row, "Sheet"), Column = at(row, "Column"), Type = at(row, "Type"), Page = at(row, "Page"), Note = at(row, "Note"), Requires = at(row, "Requires") };
                    string col = ColumnTag(xml, st.Sheet, st.Column);
                    if (col == null) { m_problem = st.Sheet + " > " + st.Column + " is not in package.xml"; continue; }
                    st.IsInteger = Attr(col, "dataType") == "Integer";
                    double d; if (double.TryParse(Attr(col, "defaultValue"), NumberStyles.Float, INV, out d)) st.Default = d;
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
        private string Words(Setting s, double v)
        {
            if (double.IsNaN(v)) return "blank";
            if (!s.IsList) return Plain(v);
            Pick p = s.Choices.FirstOrDefault(q => q.Code == v); return p == null ? Plain(v) : p.Name;
        }

        // what this Build has for a setting: its own row of the setting's sheet, else the package default
        private string Here(Setting s)
        {
            double v = double.NaN; bool own = false;
            try
            {
                DataSheet ds = this.Scenario == null ? null : this.Scenario.GetDataSheet("lucasCore_" + s.Sheet);
                if (ds != null && ds.HasData()) { DataRow r = ds.GetDataRow(); if (r != null && r[s.Column] != DBNull.Value) { v = Number(r[s.Column]); own = true; } }
            }
            catch (Exception) { }
            if (own) return "This Build: " + Words(s, v) + ".";
            return double.IsNaN(s.Default) ? "This Build: blank here (the package default, or what a dependency sets)." : "This Build: " + Words(s, s.Default) + " (blank here: the package default, unless a dependency sets it).";
        }

        // ---- changes ------------------------------------------------------------------------------------------------------------------
        private void Modify(DataRow row, string column, object value)
        {
            object now = row[column];
            if (Equals(now, value) || Convert.ToString(now, INV) == Convert.ToString(value, INV)) return;
            Sheet.BeginModifyRows(); row[column] = value ?? DBNull.Value; Sheet.EndModifyRows();
        }

        // a new line: of a new member (member == null), or one more setting of a member
        private void AddLine(string member)
        {
            if (m_settings.Count == 0) return;
            List<DataRow> rows = Rows();
            if (member == null)
            {
                HashSet<string> names = new HashSet<string>(rows.Select(r => Cell(r, "Member")), StringComparer.OrdinalIgnoreCase);
                int n = names.Count + 1; while (names.Contains("Member " + n)) n++;
                member = "Member " + n;
            }
            HashSet<string> used = new HashSet<string>(rows.Where(r => Cell(r, "Member") == member).Select(r => Cell(r, "Setting")));
            Setting next = m_settings.FirstOrDefault(s => !used.Contains(s.Key)); if (next == null) return;
            DataSheet ds = Sheet; DataTable dt = ds.GetData();
            ds.BeginAddRows(); DataRow nr = dt.NewRow(); nr["Member"] = member; nr["Setting"] = next.Key; dt.Rows.Add(nr); ds.EndAddRows();
            m_shown = null; RefreshControls();
        }

        // ---- the table: one line per row of the sheet, rebuilt when the rows change and refreshed in place otherwise ----------------
        private void Build(List<DataRow> rows)
        {
            m_table.SuspendLayout();
            m_table.Controls.Clear(); m_table.RowStyles.Clear(); m_table.RowCount = 0;
            Action<Control[]> line = cs => { int i = m_table.RowCount; m_table.RowCount = i + 1; m_table.RowStyles.Add(new RowStyle(SizeType.AutoSize)); for (int k = 0; k < cs.Length; k++) if (cs[k] != null) m_table.Controls.Add(cs[k], k, i); };
            Func<string, Label> head = t => new Label { Text = t, AutoSize = true, Font = new Font(this.Font, FontStyle.Bold), Margin = new Padding(3, 3, 12, 3), Tag = Fit.Fixed };
            if (rows.Count > 0) line(new Control[] { null, head("Member"), head("Setting it changes"), head("Value in the member"), null, null });
            foreach (DataRow row in rows)
            {
                DataRow rw = row;
                var name = Box(150); name.TextAlign = HorizontalAlignment.Left;
                // a renamed line takes its member's other lines with it when it was the member's first line
                name.Validated += (s, e) =>
                {
                    if (Refreshing) return; string v = name.Text.Trim(); string was = Cell(rw, "Member"); if (v.Length == 0 || v == was) { RefreshControls(); return; }
                    List<DataRow> mine = Rows().Where(r => Cell(r, "Member") == was).ToList();
                    Sheet.BeginModifyRows(); foreach (DataRow r in (mine.Count > 0 && mine[0] == rw ? mine : new List<DataRow> { rw })) r["Member"] = v; Sheet.EndModifyRows();
                    m_shown = null; RefreshControls();
                };
                var set = List(300);
                set.SelectionChangeCommitted += (s, e) => { var it = set.SelectedItem as Setting; if (it != null && it.Key != Cell(rw, "Setting")) { Sheet.BeginModifyRows(); rw["Setting"] = it.Key; rw["Value"] = DBNull.Value; Sheet.EndModifyRows(); } RefreshControls(); };
                var pick = List(300);
                pick.SelectionChangeCommitted += (s, e) => { var it = pick.SelectedItem as Pick; if (it != null) Modify(rw, "Value", it.Code); RefreshControls(); };
                var num = Box(80);
                num.Validated += (s, e) =>
                {
                    if (Refreshing) return; Setting st = Find(Cell(rw, "Setting")); string v = num.Text.Trim(); double d;
                    if (v.Length == 0) Modify(rw, "Value", DBNull.Value);
                    else if (st != null && double.TryParse(v, NumberStyles.Float, CultureInfo.CurrentCulture, out d) && d >= st.Min && d <= st.Max && (!st.IsInteger || d == Math.Floor(d))) Modify(rw, "Value", d);
                    RefreshControls();
                };
                var value = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0) };
                var range = new Label { AutoSize = true, ForeColor = SystemColors.GrayText, Margin = new Padding(0, 7, 6, 3), Tag = Fit.Fixed };
                value.Controls.Add(pick); value.Controls.Add(num); value.Controls.Add(range);
                var more = new Button { Text = "+ setting", AutoSize = true, FlatStyle = FlatStyle.Flat, Margin = new Padding(3, 3, 6, 3) };
                m_tip.SetToolTip(more, "Add another setting to this member, for a member that combines two");
                more.Click += (s, e) => AddLine(Cell(rw, "Member"));
                var rm = new Button { Text = "✕", Width = 26, Height = 24, FlatStyle = FlatStyle.Flat, ForeColor = Color.Firebrick, Margin = new Padding(3, 3, 3, 3) };
                m_tip.SetToolTip(rm, "Remove this line (a member with no lines left is removed)");
                rm.Click += (s, e) => { Sheet.DeleteRows(new[] { rw }); m_shown = null; RefreshControls(); };
                var note = new Label { AutoSize = true, MaximumSize = new Size(360, 0), ForeColor = SystemColors.GrayText, Margin = new Padding(3, 7, 3, 3) };
                line(new Control[] { rm, name, set, value, more, note });
            }
            m_table.ResumeLayout(true);
        }

        protected override void ShowData()
        {
            List<DataRow> rows = Rows();
            string ids = string.Join(",", rows.Select(r => r.GetHashCode().ToString()));
            if (ids != m_shown) { Build(rows); m_shown = ids; }
            var problems = new List<string>(); string last = null;
            for (int i = 0; i < rows.Count; i++)
            {
                DataRow r = rows[i]; string member = Cell(r, "Member"); Setting st = Find(Cell(r, "Setting")); double v = Number(r["Value"]);
                var name = (TextBox)m_table.GetControlFromPosition(1, i + 1);   // line 0 is the header
                var set = (ComboBox)m_table.GetControlFromPosition(2, i + 1);
                var value = (FlowLayoutPanel)m_table.GetControlFromPosition(3, i + 1);
                var note = (Label)m_table.GetControlFromPosition(5, i + 1);
                var pick = (ComboBox)value.Controls[0]; var num = (TextBox)value.Controls[1]; var range = (Label)value.Controls[2];
                if (!name.Focused) name.Text = member;
                name.ForeColor = member == last ? SystemColors.GrayText : SystemColors.WindowText; last = member;   // a member's further lines read as its continuation
                // the settings this line may take: every setting its member's other lines do not have
                HashSet<string> taken = new HashSet<string>(rows.Where(o => o != r && Cell(o, "Member") == member).Select(o => Cell(o, "Setting")));
                set.BeginUpdate(); set.Items.Clear(); foreach (Setting s in m_settings) if (!taken.Contains(s.Key) || s == st) set.Items.Add(s);
                set.SelectedItem = st; set.EndUpdate();
                bool list = st != null && st.IsList; pick.Visible = list; num.Visible = st != null && !list; range.Visible = st != null && !list;
                if (st == null) { note.Text = Cell(r, "Setting").Length == 0 ? "Choose the setting." : "\"" + Cell(r, "Setting") + "\" is not a setting this version of the package lists."; problems.Add(member + ": a line has no setting the package lists"); continue; }
                if (list)
                {
                    pick.BeginUpdate(); pick.Items.Clear(); foreach (Pick p in st.Choices) pick.Items.Add(p);
                    pick.SelectedItem = st.Choices.FirstOrDefault(p => p.Code == v); pick.EndUpdate();
                }
                else
                {
                    if (!num.Focused) num.Text = double.IsNaN(v) ? "" : v.ToString("0.############", CultureInfo.CurrentCulture);
                    range.Text = string.Format("({0} to {1})", Plain(st.Min), Plain(st.Max));
                }
                note.Text = st.Note + " " + Here(st) + " Set on the " + st.Page + " page.";
                if (double.IsNaN(v)) problems.Add(member + ": no value chosen for " + st.Label);
                if (taken.Contains(st.Key)) problems.Add(member + " sets " + st.Label + " twice");
            }
            int members = rows.Select(r => Cell(r, "Member")).Distinct().Count();
            m_add.Enabled = m_settings.Count > 0;
            m_state.ForeColor = problems.Count > 0 || m_problem.Length > 0 ? Color.Firebrick : SystemColors.GrayText;
            m_state.Text = m_settings.Count == 0 ? "The page could not read the list of settings (defaults/ensemble/settings.csv): " + m_problem
                : rows.Count == 0 ? "No members yet: Add a member, name it and choose the setting it changes. The uncertainty plan asks for 10 to 20 members."
                : problems.Count > 0 ? "To fix before the member Builds are made: " + string.Join("; ", problems.Distinct().Take(4)) + "."
                : string.Format("{0} member{1}, with this Build {2} Builds in the ensemble. Save, then make the member Builds: Rscript tools/new-ensemble.R <library> --build={3} (add --dry-run to see the list checked first).",
                                members, members == 1 ? "" : "s", members + 1, this.Scenario == null ? "<this Build's id>" : this.Scenario.Id.ToString());
        }
    }
}
