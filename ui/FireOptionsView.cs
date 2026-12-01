// =============================================================================
// FireOptionsView.cs - the Fire page of a projection: which fire method, and each method's settings
// =============================================================================
// Single-row sheet lucasCore_FireOptions, unchanged (stage 9 reads it). The three methods are radio buttons; each method's settings
// sit in their own group, enabled only when that method is chosen. Blank still means default: the fire group Fire, the burn
// probability of Data Sources (FSim CONUS 270 m), ignitions from the burn probability, a 5,000 m ignition smoothing.
// =============================================================================
using System;
using System.Collections.Generic;
using System.Data;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Windows.Forms;
using SyncroSim.Core;

namespace lucasCoreUI
{
    public class FireOptionsView : LucasView
    {
        protected override string SheetName { get { return "lucasCore_FireOptions"; } }

        private class Item { public object Key; public string Name; public override string ToString() { return Name; } }

        private readonly Choice m_method = new Choice("FireMethod", 1);
        private readonly Choice m_ign = new Choice("IgnitionSource", 1);
        private readonly Choice m_years = new Choice("FireYears", 1);   // (to-do 9, lucasCore 2.2: src/fire-climate.R)
        private readonly ComboBox m_group = List(260);
        private readonly CheckBox m_slope = new CheckBox { Text = "Slope selectivity: burned share by slope from the fire record", AutoSize = true, Margin = new Padding(3, 5, 3, 3) };
        private readonly TextBox m_bp = new TextBox { Width = 460, Margin = new Padding(3, 3, 6, 3) };
        private readonly Button m_bpBrowse = new Button { Text = "Browse...", AutoSize = true };
        private readonly TextBox m_bw = Box(70);
        private readonly TextBox m_lib = new TextBox { Width = 460, Margin = new Padding(3, 3, 6, 3) };
        private readonly Button m_libBrowse = new Button { Text = "Browse...", AutoSize = true };
        private readonly TextBox m_rid = Box(70);
        // (to-do 2, lucasCore 2.3: src/fire-severity.R)
        private readonly CheckBox m_patch = new CheckBox { Text = "Severity patches: high, medium and low come in patches within a fire", AutoSize = true, Margin = new Padding(3, 5, 3, 3) };
        private readonly CheckBox m_high = new CheckBox { Text = "No high severity soon after a high-severity fire", AutoSize = true, Margin = new Padding(3, 5, 3, 3) };
        private readonly TextBox m_gap = Box(50);
        private GroupBox m_g1, m_g2, m_g3, m_gy, m_gs;
        // the Fire row of Projection Transitions (rate units, shared draw, protected land), moved here from the Transitions page (user
        // 2026-11-14: "Should we move it to Fire so its all contained in one place?"; TransitionWalk.cs). The row stays in that sheet
        private readonly TransitionWalk m_walk;
        private readonly Label m_walkInfo = Note("");
        private bool m_own;
        private DataSheet Tr() { return TransitionWalk.OwnOrDependency(this.Scenario, TransitionWalk.TRANSITIONS, out m_own); }
        private DataSheet Al() { bool o; return TransitionWalk.OwnOrDependency(this.Scenario, TransitionWalk.ALLOCATION, out o); }
        private List<Item> m_groups = new List<Item>();

        public FireOptionsView()
        {
            this.SuspendLayout();
            m_walk = new TransitionWalk(new[] { TransitionWalk.FIRE }, Tr, Al, () => Refreshing, () => RefreshControls());
            m_walk.Title[TransitionWalk.FIRE] = "Burned area each year";
            m_walk.FamilyNote[TransitionWalk.FIRE] = "The drawn historical year's burned share of each unit.";
            m_walk.FireWhere = "By the fire method below.";
            Root.RowStyles.Add(new RowStyle(SizeType.AutoSize)); Root.Controls.Add(m_walk.Host);
            Root.RowStyles.Add(new RowStyle(SizeType.AutoSize)); Root.Controls.Add(m_walkInfo);
            var top = Column();
            var gr = Row(); gr.Controls.Add(Caption("Fire group:")); gr.Controls.Add(m_group); top.Controls.Add(gr);
            top.Controls.Add(Option(m_method, 1, "1. Historical rates: each year burns the drawn historical year's share of each pyrome"));
            top.Controls.Add(Option(m_method, 2, "2. Burn probability: as 1, with spread and ignitions guided by a burn-probability map"));
            top.Controls.Add(Option(m_method, 3, "3. lucasFireC2F seasons: each year takes a whole simulated fire season (perimeters and severity)"));
            top.Controls.Add(Wrapped("Methods 1 and 2 keep each pyrome's burned area from the drawn year, use the drawn year's own mix of low, medium and high severity, and size fires from the interagency perimeters (an ST-Sim size distribution from the first projection year). Method 3 takes all of that from the C2F season.", 680));
            AddGroup(Group("Fire method", top));

            var c1 = Column(); c1.Controls.Add(m_slope);
            c1.Controls.Add(Wrapped("Each cell's fire probability is scaled by how much more (or less) its slope burned in the historical record, rescaled within the pyrome so the pyrome's burned area holds.", 680));
            m_g1 = Group("Method 1: historical rates", c1); AddGroup(m_g1);

            var c2 = Column();
            var b = Row(); b.Controls.Add(Caption("Burn probability raster:")); b.Controls.Add(m_bp); b.Controls.Add(m_bpBrowse); c2.Controls.Add(b);
            c2.Controls.Add(Wrapped("Blank = the Data Sources burn probability (FSim CONUS LF2020, 270 m). WRC or a lucasFireC2F burn probability work too. It replaces slope selectivity, which it already holds.", 680));
            var ig = Row(); ig.Controls.Add(Caption("Ignitions from:")); ig.Controls.Add(Option(m_ign, 1, "the burn probability")); ig.Controls.Add(Option(m_ign, 2, "FPA-FOD ignition density")); c2.Controls.Add(ig);
            var bwr = Row(); bwr.Controls.Add(Caption("Ignition smoothing (m):")); bwr.Controls.Add(m_bw); bwr.Controls.Add(Note("FPA-FOD fire origins smoothed with a Gaussian of this width (blank = 5000)")); c2.Controls.Add(bwr);
            m_g2 = Group("Method 2: burn probability", c2); AddGroup(m_g2);

            var c3 = Column();
            var l = Row(); l.Controls.Add(Caption("lucasFireC2F library:")); l.Controls.Add(m_lib); l.Controls.Add(m_libBrowse); c3.Controls.Add(l);
            var r = Row(); r.Controls.Add(Caption("Result scenario Id:")); r.Controls.Add(m_rid); r.Controls.Add(Note("a C2F run or merge whose stage 8 wrote the per-burn effects table")); c3.Controls.Add(r);
            c3.Controls.Add(Wrapped("One-way coupling: the C2F run is made first, and each projection year and iteration draws one of its seasons. Dynamic coupling (fuels and climate passed back to C2F every N years) comes later.", 680));
            m_g3 = Group("Method 3: lucasFireC2F seasons", c3); AddGroup(m_g3);

            var cy = Column();
            cy.Controls.Add(Option(m_years, 1, "As this setup draws them: each projection year takes a reference year at random"));
            cy.Controls.Add(Option(m_years, 2, "From the Projection Climate result: each year draws among the reference years whose fire season was most like its own"));
            cy.Controls.Add(Wrapped("The second choice makes fire follow each climate future: a hotter, drier fire season draws more of the big fire years, up to the worst on record. The setup then holds a fixed pattern map and the drawn year's burned area and severity mix as a lookup, and every projection from it needs a Projection Climate result that depends on this setup (Projection Climate > Fire and Climate). With several fire units the drawn year sets the study area's total, and each unit keeps its long-run share. Methods 1 and 2.", 680));
            m_gy = Group("Fire years and climate", cy); AddGroup(m_gy);

            var cs = Column(); cs.Controls.Add(m_patch);
            cs.Controls.Add(Wrapped("Without it each burned cell takes its severity from the drawn year's mix on its own, so the three are speckled across a fire and every cover type gets the same mix. With it the setup fits severity in the fire record to terrain, state class and age, and builds patch surfaces from terrain, the vegetation at the projection's start and a random field, split at the record's mix; the burned area holds, and each year still takes the drawn year's mix.", 680));
            cs.Controls.Add(m_high);
            var gp = Row(); gp.Controls.Add(Caption("Years without high severity:")); gp.Controls.Add(m_gap); gp.Controls.Add(Note("after a high-severity fire (blank = 5)")); cs.Controls.Add(gp);
            cs.Controls.Add(Wrapped("A cell that burned at high severity cannot burn at high severity again for this many years (it can still burn at medium or low, so it also burns a little less often). In the fire record no high severity followed high severity within 5 years.", 680));
            m_gs = Group("Severity patches and high-severity reburns (methods 1 and 2, fire years from the Projection Climate result)", cs); AddGroup(m_gs);
            EndGroups();

            m_group.SelectionChangeCommitted += (s, e) => { var i = m_group.SelectedItem as Item; Write("TransitionGroupId", i == null ? DBNull.Value : i.Key); };
            m_slope.CheckedChanged += (s, e) => { if (!Refreshing) Write("SlopeSelectivity", m_slope.Checked); };
            m_patch.CheckedChanged += (s, e) => { if (!Refreshing) Write("SeverityPatches", m_patch.Checked); };
            m_high.CheckedChanged += (s, e) => { if (!Refreshing) { Write("HighSeverityRule", m_high.Checked); RefreshControls(); } };
            m_bp.Validated += (s, e) => { if (!Refreshing) Write("BurnProbabilityFile", m_bp.Text.Trim().Length == 0 ? (object)DBNull.Value : m_bp.Text.Trim()); };
            m_lib.Validated += (s, e) => { if (!Refreshing) Write("C2FLibrary", m_lib.Text.Trim().Length == 0 ? (object)DBNull.Value : m_lib.Text.Trim()); };
            BindNumber(m_bw, () => Sheet, "IgnitionBandwidth", false); BindNumber(m_rid, () => Sheet, "C2FScenarioId", true); BindNumber(m_gap, () => Sheet, "HighSeverityGap", true);
            m_bpBrowse.Click += (s, e) => Browse(m_bp, "BurnProbabilityFile", "Rasters (*.tif;*.tiff;*.img;*.vrt)|*.tif;*.tiff;*.img;*.vrt|All files (*.*)|*.*");
            m_libBrowse.Click += (s, e) => Browse(m_lib, "C2FLibrary", "SyncroSim libraries (*.ssim)|*.ssim");
            this.ResumeLayout(false);
        }

        private void Browse(TextBox t, string column, string filter)
        {
            using (var dlg = new OpenFileDialog { Filter = filter })
            {
                if (dlg.ShowDialog(this) != DialogResult.OK) return;
                t.Text = dlg.FileName; Write(column, dlg.FileName); RefreshControls();
            }
        }

        public override void LoadDataFeed(DataFeed dataFeed)
        {
            base.LoadDataFeed(dataFeed);
            if (this.Scenario != null) { try { m_walk.Ms.Load(this.Scenario.Project, this.Scenario); } catch (Exception) { } }
            m_walk.Rebuild();
            m_groups = this.DataFeed.Project.GetDataSheet("stsim_TransitionGroup").GetData().Rows.Cast<DataRow>()
                .Where(x => x.RowState != DataRowState.Deleted && !Convert.ToString(x["Name"]).EndsWith("[Type]"))
                .Select(x => new Item { Key = Convert.ToInt32(x["TransitionGroupId"]), Name = Convert.ToString(x["Name"]) }).OrderBy(x => x.Name).ToList();
            RefreshControls();
        }

        protected override void OnChoiceChanged(Choice c) { RefreshControls(); }

        protected override void ShowData()
        {
            Tr(); m_walk.Editable = m_own && !(this.Scenario != null && this.Scenario.IsResult) && this.ShouldEnableView();
            m_walk.Show();
            m_walkInfo.Text = !m_walk.Shows(TransitionWalk.FIRE) ? "No Fire row in the Land Use tables: open Land Use once to fill them from the defaults."
                            : !m_own ? "The burned-area settings come from a dependency (read-only here); give this scenario its own Land Use tables to change them." : "";
            m_walkInfo.Visible = m_walkInfo.Text.Length > 0;
            ShowChoice(m_method); ShowChoice(m_ign); ShowChoice(m_years);
            object gid = Value("TransitionGroupId");
            m_group.BeginUpdate(); m_group.Items.Clear(); m_group.Items.Add(new Item { Key = DBNull.Value, Name = "(Fire)" });
            int idx = 0; foreach (Item i in m_groups) { m_group.Items.Add(i); if (gid != DBNull.Value && Convert.ToInt32(i.Key) == Convert.ToInt32(gid)) idx = m_group.Items.Count - 1; }
            m_group.SelectedIndex = idx; m_group.EndUpdate();
            object sl = Value("SlopeSelectivity"); m_slope.Checked = sl == DBNull.Value || Convert.ToBoolean(sl);
            m_bp.Text = Show(Value("BurnProbabilityFile")); m_bw.Text = Show(Value("IgnitionBandwidth"));
            m_lib.Text = Show(Value("C2FLibrary")); m_rid.Text = Show(Value("C2FScenarioId"));
            object sp = Value("SeverityPatches"); m_patch.Checked = sp != DBNull.Value && Convert.ToBoolean(sp);
            object rb = Value("HighSeverityRule"); m_high.Checked = rb != DBNull.Value && Convert.ToBoolean(rb); m_gap.Text = Show(Value("HighSeverityGap"));
            int m = IntValue("FireMethod", 1);
            m_g1.Enabled = m == 1; m_g2.Enabled = m == 2; m_g3.Enabled = m == 3; m_gy.Enabled = m != 3;
            m_gs.Enabled = (m == 1 || m == 2) && IntValue("FireYears", 1) == 2; m_gap.Enabled = m_high.Checked;
        }
    }
}
