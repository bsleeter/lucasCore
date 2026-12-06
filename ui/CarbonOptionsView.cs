// =============================================================================
// CarbonOptionsView.cs - the Carbon Method page (first page of Carbon Assumptions): the dead organic matter method, the soil organic
// carbon source, and a Fill button that writes the method's rows into the other Carbon Assumptions sheets
// =============================================================================
// Single-row sheet lucasCore_CarbonOptions: DeadOrganicMatterModel 4 = FIA measured dead wood (default), 3 = CBM defaults (1 and 2, the
// FIA condition-pool options, are no longer offered, user 2026-10-28; stage 3 still reads them); SoilCarbonModel 1 = gNATSGO, 2 = CBM
// defaults, blank = gNATSGO with FIA measured dead wood and CBM with CBM defaults (the page shows the one that applies). Fill loads
// defaults/carbon-assumptions/<method>/<sheet>.csv (tools/make_carbon_presets.R) into each sheet of this scenario, replacing its rows -
// the same rows stage 3 uses when the sheets were never filled. Two settings an ensemble member can change (to-do 1, user 2026-12-05):
// SoilTargetPercent, the gNATSGO target as a percentage of the mean (blank = 100, written blank at 100), and SpinupFireInterval, 1 or
// blank = LANDFIRE replacement fire, 2 = replacement and mixed-severity fire together.
// =============================================================================
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;
using SyncroSim.Core;

namespace lucasCoreUI
{
    public class CarbonOptionsView : LucasView
    {
        protected override string SheetName { get { return "lucasCore_CarbonOptions"; } }

        private readonly Choice m_dom = new Choice("DeadOrganicMatterModel", 4);
        private readonly Choice m_soil = new Choice("SoilCarbonModel", 1);
        private readonly Choice m_fire = new Choice("SpinupFireInterval", 1);
        private readonly TextBox m_pct = Box(60), m_nfDraws = Box(60);
        private readonly Label m_nfNote = new Label { AutoSize = true, MaximumSize = new Size(620, 0), ForeColor = Color.Firebrick, Margin = new Padding(22, 0, 3, 3) };
        private readonly Label m_pctNote = new Label { AutoSize = true, MaximumSize = new Size(620, 0), ForeColor = Color.Firebrick, Margin = new Padding(22, 0, 3, 3) };
        private readonly Button m_fill =new Button { AutoSize = true, Margin = new Padding(3, 3, 12, 3) };
        private readonly Label m_state = new Label { AutoSize = true, MaximumSize = new Size(640, 0), Margin = new Padding(3, 8, 3, 3) };
        private bool m_filled, m_done;

        // sheet, preset file (defaults/carbon-assumptions/<method>/<file>.csv), page name
        private static readonly string[][] Sheets = {
            new[] { "lucasCore_GrowthInput", "growth-inputs", "Growth Inputs" },
            new[] { "lucasCore_CbmCrosswalk", "cbm-crosswalk", "CBM Crosswalk" },
            new[] { "lucasCore_DomParameter", "dom-parameters", "Dead Organic Matter Parameters" },
            new[] { "lucasCore_LiveTurnover", "live-turnover", "Live Turnover" },
            new[] { "lucasCore_Spinup", "spin-up", "Spin-up" },
            new[] { "lucasCore_DisturbanceFlow", "disturbance-flows", "Disturbance Flows" },
            new[] { "lucasCore_FireSnagShare", "fire-snag-share", "Fire Snag Share" },
            new[] { "lucasCore_DecayCalibrationSetting", "decay-calibration-settings", "Decay Calibration Settings" },
            new[] { "lucasCore_MatureAge", "mature-age", "Mature Age by Forest Type" },
            new[] { "lucasCore_FixedDecayMultiplier", "fixed-decay-multipliers", "Fixed Decay Multipliers" },
            new[] { "lucasCore_NonForestGrowth", "nonforest-growth", "Grassland, Shrubland and Wetland Carbon: growth" },
            new[] { "lucasCore_NonForestRate", "nonforest-rates", "Grassland, Shrubland and Wetland Carbon: rates" } };
        // a scenario counts as filled when any of these has rows (stage 3's rule)
        private static readonly string[] Key = { "lucasCore_CbmCrosswalk", "lucasCore_DomParameter", "lucasCore_DisturbanceFlow" };
        // the pages Fill writes, for its prompt: the two grassland tables are one page (to-do 42, 2026-11-05: the prompt named them by
        // their old sheet names, Non-Forest Growth and Non-Forest Rates)
        private static IEnumerable<string> PageNames()
        {
            return Sheets.Select(x => x[2].IndexOf(": ", StringComparison.Ordinal) > 0 ? x[2].Substring(0, x[2].IndexOf(": ", StringComparison.Ordinal)) + " (growth and rates)" : x[2]).Distinct();
        }

        public CarbonOptionsView()
        {
            this.SuspendLayout();
            var d = Column();
            d.Controls.Add(Option(m_dom, 4, "FIA measured dead wood (default)"));
            d.Controls.Add(Wrapped("Decay rates are calibrated to FIA's measured down woody material and standing dead trees in mature stands: snag, down log and fine woody debris rates by ecodivision, litter and duff rates by ecodivision and forest type. Snag fall comes from remeasured dead trees; fire and clearcut flows are fitted to FIA plots after those events. Needs the FIA DataMart Folder (with the <ST>_COND_DWM_CALC tables) in Data Sources.", 620));
            d.Controls.Add(Option(m_dom, 3, "CBM defaults (no calibration)"));
            d.Controls.Add(Wrapped("Every dead pool uses the CBM-CFS3 default decay and snag fall rates, with the LUCAS fire and clearcut flows, as the CONUS 1 km model did.", 620));
            AddGroup(Group("Dead organic matter", d));
            var s = Column();
            s.Controls.Add(Option(m_soil, 1, "gNATSGO"));
            s.Controls.Add(Wrapped("Soil decay is calibrated so the spin-up's soil carbon matches each ecodivision and forest type's mean gNATSGO soil organic carbon (Data Sources: Soil Carbon).", 620));
            s.Controls.Add(Option(m_soil, 2, "CBM defaults"));
            s.Controls.Add(Wrapped("Soil keeps the CBM-CFS3 default decay rates, so soil carbon comes from the spin-up alone. (SoilGrids is planned as a further source.)", 620));
            var tr = Row(); tr.Margin = new Padding(19, 0, 0, 0); tr.Controls.Add(Caption("gNATSGO target:")); tr.Controls.Add(m_pct); tr.Controls.Add(Caption("% of the gNATSGO mean (25 to 200; blank = 100)"));
            s.Controls.Add(tr);
            s.Controls.Add(Wrapped("With gNATSGO, every ecodivision and forest type's target is this percentage of its gNATSGO mean. 100 is the map as it is. gNATSGO has no stated error for a mean, so another value is an assumed range: an ensemble member can use, for example, 80 or 120 to show what a lower or higher soil carbon map would do. It changes nothing with CBM defaults.", 620));
            s.Controls.Add(m_pctNote);
            AddGroup(Group("Soil organic carbon", s));
            var fi = Column();
            fi.Controls.Add(Option(m_fire, 1, "Replacement fire (default)"));
            fi.Controls.Add(Wrapped("The spin-up grows each forest type through cycles that end in a stand-replacing disturbance. The length of a cycle is LANDFIRE's replacement-fire return interval for the type in each ecodivision (Build result: Spin-up Return Intervals).", 620));
            fi.Controls.Add(Option(m_fire, 2, "Replacement and mixed-severity fire"));
            fi.Controls.Add(Wrapped("The cycle ends at replacement or mixed-severity fire, whichever comes first: the two yearly rates are added, so the interval is shorter and the forest starts with less carbon in old wood and soil. Both intervals are in the LANDFIRE table. A row of the Spin-up page that sets a return interval still wins.", 620));
            AddGroup(Group("Spin-up fire return interval", fi));
            // Non-forest draws in the run (uncertainty plan, work package 5; src/nonforest-draws.R)
            var nd = Column();
            var nr = Row(); nr.Controls.Add(Caption("Non-forest draws in the run:")); nr.Controls.Add(m_nfDraws); nr.Controls.Add(Caption("blank = none (the package default); a whole number from 1 to 100"));
            nd.Controls.Add(nr);
            nd.Controls.Add(Wrapped("With a number here, each iteration of a run uses its own draw of the grassland, shrubland and emergent wetland rates: iteration 1 uses draw 1, iteration 2 draw 2, and the iteration after the last draw the package's own rates. For grassland and shrubland a draw resamples the sample windows behind each ecodivision's productivity and soil carbon (measured), and changes each literature value, such as a turnover or decay rate, by a factor from an assumed spread of plus or minus 20 percent (90 percent of draws). For emergent wetlands every regional target (productivity, live carbon, litter, soil carbon, burial) is a literature value and is changed the same way. Each draw's starting pools are the steady state of its own rates, so a run of it does not drift. Wetland methane keeps its share of the soil's emission; its own uncertainty is set on Wetland Methane. Cropland, pasture and forested wetland rates are not drawn.", 620));
            nd.Controls.Add(Wrapped("With FIA draws in the run (Growth Curve Options) also set, give the same number in both: each iteration then has one draw of the forest rates and one of the non-forest rates, drawn independently.", 620));
            nd.Controls.Add(m_nfNote);
            AddGroup(Group("Non-forest rate draws", nd));
            m_nfDraws.Validated += (o, e) =>
            {
                if (Refreshing) return; string t = m_nfDraws.Text.Trim(); int v; m_nfNote.Text = "";
                if (t.Length == 0) Write("NonForestDraws", DBNull.Value);
                else if (int.TryParse(t, out v) && v >= 1 && v <= 100) Write("NonForestDraws", v);
                else m_nfNote.Text = "The number of draws must be a whole number from 1 to 100; the entry was put back.";
                RefreshControls();
            };
            m_pct.Validated += (o, e) =>
            {
                if (Refreshing) return; string t = m_pct.Text.Trim(); double v; m_pctNote.Text = "";
                if (t.Length == 0) Write("SoilTargetPercent", DBNull.Value);
                else if (double.TryParse(t, out v) && v >= 25 && v <= 200) Write("SoilTargetPercent", v == 100 ? (object)DBNull.Value : v);
                else m_pctNote.Text = "The target must be 25 to 200 percent; the entry was put back.";
                RefreshControls();
            };
            var f = Column();
            f.Controls.Add(Note("The other Carbon Assumptions pages hold the rates and settings the method uses. Fill writes the chosen method's rows into all of them, replacing what is there; edit any row afterwards. A scenario never filled runs with the same rows."));
            var r = Row(); r.Controls.Add(m_fill); r.Controls.Add(m_state); f.Controls.Add(r);
            AddGroup(Group("Carbon Assumptions sheets", f));
            EndGroups();
            m_fill.Click += (o, e) => Fill();
            this.ResumeLayout(false);
        }

        private int Method { get { return IntValue(m_dom.Column, m_dom.Default); } }
        private string Folder { get { return Method == 3 ? "cbm-defaults" : "fia-measured"; } }
        private string MethodName { get { return Method == 3 ? "CBM defaults" : "FIA measured dead wood"; } }

        public override void LoadDataFeed(DataFeed dataFeed)
        {
            base.LoadDataFeed(dataFeed);
            m_filled = Key.Any(k => { DataSheet ds = this.Scenario == null ? null : this.Scenario.GetDataSheet(k); return ds != null && ds.HasData(); });
            RefreshControls();
        }

        private void Fill()
        {
            if (MessageBox.Show(this, string.Format("Replace the rows of {0} with the {1} rows?", string.Join(", ", PageNames()), MethodName),
                                "Carbon Method", MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return;
            var problems = new List<string>();
            foreach (string[] x in Sheets)
            {
                DataSheet ds = this.Scenario.GetDataSheet(x[0]);
                if (ds == null) { problems.Add(x[2] + ": not in this library (run tools/sync-library.R)"); continue; }
                foreach (string p in Defaults.Load(ds, Defaults.PackageFile("defaults", "carbon-assumptions", Folder, x[1] + ".csv"), null)) problems.Add(x[2] + ": " + p);
            }
            if (Value(m_soil.Column) == DBNull.Value) Write(m_soil.Column, Method == 3 ? 2 : 1);   // the soil source the method implies, written out
            m_filled = true; m_done = true;
            m_state.Text = problems.Count == 0 ? string.Format("Filled with the {0} rows. Edit any page; Fill again to start over.", MethodName)
                                               : "Filled, except: " + string.Join("; ", problems.Take(5)) + (problems.Count > 5 ? string.Format(" (+{0} more)", problems.Count - 5) : "");
            m_state.ForeColor = problems.Count == 0 ? SystemColors.GrayText : Color.Firebrick;
            RefreshControls();
        }

        protected override void ShowData()
        {
            ShowChoice(m_dom);
            int soil = IntValue(m_soil.Column, Method == 3 ? 2 : 1);   // blank: the source the method implies
            foreach (RadioButton rb in m_soil.Buttons) rb.Checked = (int)rb.Tag == soil;
            ShowChoice(m_fire);
            if (!m_pct.Focused) { object p = Value("SoilTargetPercent"); m_pct.Text = p == DBNull.Value ? "100" : Convert.ToDouble(p).ToString("0.##"); }
            m_pct.Enabled = soil == 1;
            if (!m_nfDraws.Focused) { object nf = Value("NonForestDraws"); m_nfDraws.Text = nf == DBNull.Value ? "" : Convert.ToInt32(nf).ToString(); }
            m_fill.Text = string.Format("Fill with the {0} rows", MethodName);
            m_fill.Enabled = !(this.Scenario != null && this.Scenario.IsResult) && this.ShouldEnableView();
            if (m_done) return;
            m_state.Text = m_filled ? "The sheets have rows: a run uses them as they are."
                                    : string.Format("The sheets are empty: a run uses the {0} rows. Fill to see and edit them.", MethodName);
            m_state.ForeColor = m_filled ? SystemColors.GrayText : Color.DarkGoldenrod;
        }
    }
}
