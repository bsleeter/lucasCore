// =============================================================================
// SeaLevelView.cs - the Sea Level page of a Projection Climate scenario (to-do 2, lucasCore 2.4: src/sea-level.R, stage 11)
// =============================================================================
// Single-row sheet lucasCore_SeaLevel: Enabled, Scenario (1-5 = 0.3 to 2.0 m, blank = by the SSP),
// Percentile (1-3 = low, median, high; blank = median), Accretion (mm a year; blank = from the record), AccretionPercent (0-200,
// blank = 100; ignored when Accretion is set) and Migration (2.5, library update 2.5; blank = on: marsh moves onto dry land, farmland
// and forested wetland where the maps show it). The page shows the choices in words, the scenario a blank follows for this scenario's
// SSP (from its Climate page), and what the accretion setting now does. A result shows what its run used (Sea Level by Year).
// =============================================================================
using System;
using System.Data;
using System.Drawing;
using System.Globalization;
using System.Linq;
using System.Windows.Forms;
using SyncroSim.Core;

namespace lucasCoreUI
{
    public class SeaLevelView : LucasView
    {
        protected override string SheetName { get { return "lucasCore_SeaLevel"; } }

        private const double PCT_STEP = 5, PCT_MAX = 200, RATE_MAX = 30;
        private static readonly string[] RISE = { "0.3", "0.5", "1.0", "1.5", "2.0" };

        private readonly CheckBox m_on = new CheckBox { Text = "Sea-level rise: coastal marsh drowns to open water and shore as the sea rises", AutoSize = true, Margin = new Padding(3, 5, 3, 3) };
        private readonly Choice m_scenario = new Choice("Scenario", 0), m_pct = new Choice("Percentile", 2);
        private readonly Label m_follows = Note("");
        private readonly RadioButton m_fromRecord = new RadioButton { Text = "From the record, at a percentage of its rate", AutoSize = true, Margin = new Padding(3, 3, 18, 3) };
        private readonly RadioButton m_setRate = new RadioButton { Text = "A rate I set", AutoSize = true, Margin = new Padding(3, 3, 18, 3) };
        private readonly TrackBar m_slider = new TrackBar { Minimum = 0, Maximum = (int)(PCT_MAX / PCT_STEP), TickFrequency = 4, SmallChange = 1, LargeChange = 4, AutoSize = false, Size = new Size(300, 30), Margin = new Padding(0, 2, 0, 0) };
        private readonly TextBox m_pctBox = Box(60), m_rateBox = Box(60);
        private readonly Label m_accSays = new Label { AutoSize = true, MaximumSize = new Size(640, 0), Margin = new Padding(22, 2, 3, 8) };
        private readonly Label m_result = Note("");
        private readonly CheckBox m_migrate = new CheckBox { Text = "Marsh moves inland: dry land, farmland and swamp forest the rising sea reaches become marsh", AutoSize = true, Margin = new Padding(3, 5, 3, 3) };
        private readonly Label m_migSays = new Label { AutoSize = true, MaximumSize = new Size(640, 0), Margin = new Padding(22, 2, 3, 8) };
        private FlowLayoutPanel m_pctLine, m_rateLine;
        private GroupBox m_gRise, m_gMig, m_gAcc, m_gResult;
        private bool m_wantRate;   // "A rate I set" chosen and no rate typed yet

        private static Label End(string text) { return new Label { Text = text, AutoSize = true, Margin = new Padding(3, 7, 3, 3), Tag = Fit.Fixed }; }

        public SeaLevelView()
        {
            this.SuspendLayout();
            var top = Column(); top.Controls.Add(m_on);
            top.Controls.Add(Wrapped("Coastal marsh (emergent wetland) turns to open water, or to shore (barren), where NOAA's Sea Level Rise Viewer marsh migration maps " +
                "show it under the sea level of each projection year, less what the marsh builds up by accretion. The change is placed on the model grid as " +
                "Wetland Change: to Water and to Barren, on top of the Projection Setup's own wetland change. Inland study areas, the Great Lakes and Florida have no maps, so nothing changes there.", 680));
            top.Controls.Add(Wrapped("Needs: the NOAA marsh migration maps in Data Sources (Data Download, dataset SeaLevelMarshFolder), and the Projection Setup result among this " +
                "scenario's dependencies, added after the Build result. Projections then list this result above the Projection Setup.", 680));
            AddGroup(Group("Sea-level rise in projections (off unless ticked)", top));

            var rise = Column();
            // blank (DBNull) is its own choice, so this button writes no value
            var follow = new RadioButton { Text = "Follow this scenario's SSP: 1.0 m for SSP5-8.5, 0.5 m for the others", Tag = 0, AutoSize = true, Margin = new Padding(3, 3, 18, 3) };
            follow.CheckedChanged += (s, e) => { if (!Refreshing && follow.Checked) { Write("Scenario", DBNull.Value); RefreshControls(); } };
            m_scenario.Buttons.Add(follow); rise.Controls.Add(follow);
            rise.Controls.Add(m_follows);
            rise.Controls.Add(Option(m_scenario, 1, "0.3 m by 2100 (Low): about the rate of recent decades carried forward"));
            rise.Controls.Add(Option(m_scenario, 2, "0.5 m (Intermediate-Low): intermediate emissions, about SSP2-4.5"));
            rise.Controls.Add(Option(m_scenario, 3, "1.0 m (Intermediate): high emissions, about SSP5-8.5"));
            rise.Controls.Add(Option(m_scenario, 4, "1.5 m (Intermediate-High): high emissions with faster ice-sheet loss"));
            rise.Controls.Add(Option(m_scenario, 5, "2.0 m (High): high emissions with rapid ice-sheet loss, a low-likelihood upper bound"));
            var pr = Row(); pr.Controls.Add(Caption("Percentile:"));
            pr.Controls.Add(Option(m_pct, 1, "Low (17th)")); pr.Controls.Add(Option(m_pct, 2, "Median")); pr.Controls.Add(Option(m_pct, 3, "High (83rd)"));
            rise.Controls.Add(pr);
            rise.Controls.Add(Wrapped("The scenarios are the US interagency ones (Sweet et al. 2022), named by the global rise from 2000 to 2100. The model uses their local relative " +
                "sea level at the 1-degree grid point nearest the study area, which includes the land sinking or rising there; on the Gulf coast that is well above the global figure. " +
                "The percentile is the spread of that local rise within the scenario.", 680));
            m_gRise = Group("How high the sea rises", rise); AddGroup(m_gRise);

            var mig = Column(); mig.Controls.Add(m_migrate); mig.Controls.Add(m_migSays);
            mig.Controls.Add(Wrapped("NOAA's maps also show where marsh forms as the sea rises: on low dry land beside the marsh, and in freshwater swamp forest that salt " +
                "water reaches, which dies back to marsh (a ghost forest). The model places this as Wetland Change: to Estuarine Emergent (salt or brackish marsh) and to Palustrine " +
                "Emergent (fresh marsh). Cropland and pasture take part too, so the land-use targets then find less farmland. Developed land never becomes marsh: NOAA holds it as it is. " +
                "The trees and crops die in place: stems become standing dead wood, roots and leaves become litter, nothing is emitted at the change, and the soil stays with the cell. " +
                "Needs a Build made with lucasCore 2.5 or later, which holds these pathways.", 680));
            m_gMig = Group("Marsh migration onto upland", mig); AddGroup(m_gMig);

            var acc = Column();
            var mode = Row(); mode.Controls.Add(m_fromRecord); mode.Controls.Add(m_setRate); acc.Controls.Add(mode);
            m_pctLine = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(19, 0, 0, 0) };
            m_pctLine.Controls.Add(End("None")); m_pctLine.Controls.Add(m_slider); m_pctLine.Controls.Add(End("Twice as fast"));
            m_pctBox.Margin = new Padding(18, 3, 3, 3); m_pctLine.Controls.Add(m_pctBox); m_pctLine.Controls.Add(End("percent of the rate, 0 to 200"));
            acc.Controls.Add(m_pctLine);
            m_rateLine = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(19, 0, 0, 0) };
            m_rateLine.Controls.Add(End("Accretion:")); m_rateLine.Controls.Add(m_rateBox); m_rateLine.Controls.Add(End("mm a year, 0 to 30"));
            acc.Controls.Add(m_rateLine);
            acc.Controls.Add(m_accSays);
            acc.Controls.Add(Wrapped("NOAA's maps hold the land surface where it is today. Marsh keeps up with some of the rise by trapping sediment and building roots, so the model " +
                "subtracts the accretion of the years since the historical end from the rise before reading the maps. The rate from the record is the slowest one that matches the " +
                "emergent wetland the annual NLCD lost to open water and shore from 1992 to the historical end, against the rise over those years (the marsh it gained " +
                "inland does not offset the loss). On three Louisiana refuges it came to 7 to 8 mm a year, about the rate of the rise itself; on Dorchester County, MD, 5.7.", 680));
            m_gAcc = Group("Marsh accretion: how fast the marsh builds up", acc); AddGroup(m_gAcc);

            var res = Column();
            res.Controls.Add(m_result);
            res.Controls.Add(Wrapped("The Projection Climate log has lines beginning \"Sea Level\": the scenario and grid point, the accretion rate and how it was found, and the " +
                "change in NOAA's maps and as placed on the model grid. Projection Results > Sea Level by Year lists each year's rise, accretion, net rise and the area changed. " +
                "Limits: the maps do not know about levees, so leveed marsh drowns as if open to the sea; and NOAA's first half foot holds much dry land and swamp forest already at marsh height, so migration is read at the rise less its own lag, fitted to the record as accretion is (Sea Level by Year, Migration Lag).", 680));
            m_gResult = Group("Where to see the result", res); AddGroup(m_gResult);
            EndGroups();

            m_on.CheckedChanged += (s, e) => { if (!Refreshing) { Write("Enabled", m_on.Checked); RefreshControls(); } };
            m_migrate.CheckedChanged += (s, e) => { if (!Refreshing) { Write("Migration", m_migrate.Checked); RefreshControls(); } };
            m_fromRecord.CheckedChanged += (s, e) => { if (!Refreshing && m_fromRecord.Checked) { m_wantRate = false; Write("Accretion", DBNull.Value); RefreshControls(); } };
            m_setRate.CheckedChanged += (s, e) => { if (!Refreshing && m_setRate.Checked) { m_wantRate = true; RefreshControls(); } };
            m_slider.ValueChanged += (s, e) => { if (!Refreshing) { Write("AccretionPercent", m_slider.Value * PCT_STEP); RefreshControls(); } };
            BindRange(m_pctBox, "AccretionPercent", 0, PCT_MAX); BindRange(m_rateBox, "Accretion", 0, RATE_MAX);
            this.ResumeLayout(false);
        }

        // a number box with the sheet's own limits: blank = DBNull, anything outside the limits or not a number is put back
        private void BindRange(TextBox t, string column, double lo, double hi)
        {
            t.Validated += (s, e) =>
            {
                if (Refreshing) return;
                string v = t.Text.Trim(); double d;
                if (v.Length == 0) Write(column, DBNull.Value);
                else if (double.TryParse(v, NumberStyles.Float, CultureInfo.CurrentCulture, out d) && d >= lo && d <= hi) Write(column, d);
                RefreshControls();
            };
        }

        private static string F(double v, string format) { return v.ToString(format, CultureInfo.CurrentCulture); }
        private static bool Blank(object v) { return v == DBNull.Value || v == null; }

        // this scenario's SSP, from its Climate page (lucasCore_ProjectionClimate, another feed: read from the scenario), as the
        // ClimateScenario row's name and folder; "" when not chosen
        private string Ssp(out string code)
        {
            code = "";
            try
            {
                if (this.Scenario == null) return "";
                DataSheet pc = this.Scenario.GetDataSheet("lucasCore_ProjectionClimate");
                object id = Value(pc, "ClimateScenarioId"); if (Blank(id)) return "";
                DataRow r = this.Scenario.Project.GetDataSheet("lucasCore_ClimateScenario").GetData().Rows.Cast<DataRow>()
                    .FirstOrDefault(x => x.RowState != DataRowState.Deleted && Convert.ToInt32(x["ClimateScenarioId"]) == Convert.ToInt32(id));
                if (r == null) return "";
                code = Convert.ToString(r["Code"]); return Convert.ToString(r["Name"]);
            }
            catch (Exception) { return ""; }
        }

        // src/sea-level.R SLR$ssp: ssp585 = 1.0 m, the others 0.5 m
        private static string RiseFor(string name, string code)
        {
            string k = new string((name + " " + code).ToLowerInvariant().Where(char.IsLetterOrDigit).ToArray());
            if (k.Contains("ssp585")) return "1.0";
            if (k.Contains("ssp126") || k.Contains("ssp245") || k.Contains("ssp370")) return "0.5";
            return "";
        }

        protected override void ShowData()
        {
            object en = Value("Enabled"); bool on = !Blank(en) && Convert.ToBoolean(en);
            m_on.Checked = on;
            ShowChoice(m_scenario); ShowChoice(m_pct);

            string code, ssp = Ssp(out code), r = RiseFor(ssp, code);
            m_follows.Margin = new Padding(22, 0, 3, 6);
            m_follows.Text = ssp.Length == 0 ? "No SSP is chosen on this scenario's Climate page yet."
                           : r.Length == 0 ? "This scenario's SSP (" + ssp + ") has no sea-level scenario of its own: choose one below."
                           : "This scenario's Climate page has " + ssp + ": " + r + " m.";

            object rate = Value("Accretion"), pct = Value("AccretionPercent");
            bool rateMode = !Blank(rate) || m_wantRate;
            m_fromRecord.Checked = !rateMode; m_setRate.Checked = rateMode;
            double p = Blank(pct) ? 100 : Math.Min(PCT_MAX, Math.Max(0, Convert.ToDouble(pct)));
            m_slider.Value = (int)Math.Round(p / PCT_STEP);
            if (!m_pctBox.Focused) m_pctBox.Text = Blank(pct) ? "" : Show(pct);
            if (!m_rateBox.Focused) m_rateBox.Text = Show(rate);
            m_pctLine.Enabled = !rateMode; m_rateLine.Enabled = rateMode;
            m_accSays.Text = rateMode ? RateSays(rate) : PercentSays(p);

            object mg = Value("Migration"); bool migrate = Blank(mg) || Convert.ToBoolean(mg);
            m_migrate.Checked = migrate;
            m_migSays.Text = migrate ? "On (the default): marsh moves inland where the maps show it, as well as drowning at its seaward edge."
                                     : "Off: marsh only drowns; no dry land or swamp forest becomes marsh. Use it to see the loss without the gain.";
            m_gRise.Enabled = on; m_gMig.Enabled = on; m_gAcc.Enabled = on;
            m_result.Text = ResultSays(); m_result.Visible = m_result.Text.Length > 0;
        }

        private static string PercentSays(double p)
        {
            if (p <= 0) return "At 0%: no accretion. The marsh drowns as NOAA's maps show it for the full rise, the fastest loss this page can give.";
            if (p == 100) return "At 100% (blank): the rate from the record, as it is. The run finds it from this study area's annual NLCD and reports it in its log.";
            if (p < 100) return "At " + F(p, "0") + "%: the marsh builds up " + F(p / 100, "0.##") + " times as fast as the record shows, so it falls behind the rise sooner and more of it drowns.";
            return "At " + F(p, "0") + "%: the marsh builds up " + F(p / 100, "0.##") + " times as fast as the record shows, so it keeps up with more of the rise and less of it drowns.";
        }

        private static string RateSays(object rate)
        {
            if (Blank(rate)) return "Type a rate in mm a year. Until one is set, the run takes the rate from the record.";
            double a = Convert.ToDouble(rate);
            return "At " + F(a, "0.#") + " mm a year the marsh builds up " + F(a, "0.#") + " cm a decade, whatever the record shows; the percentage above is not used. " +
                   (a == 0 ? "No accretion: the marsh drowns as NOAA's maps show it for the full rise." : "Where the sea rises faster than that, the marsh drowns.");
        }

        // a result: what its run used, from Sea Level by Year (the first projection year's row)
        private string ResultSays()
        {
            try
            {
                if (this.Scenario == null || !this.Scenario.IsResult) return "";
                DataSheet o = this.Scenario.GetDataSheet("lucasCore_OutputSeaLevel"); if (o == null || !o.HasData()) return "This result made no sea-level change.";
                DataRow[] rows = o.GetData().Rows.Cast<DataRow>().Where(x => x.RowState != DataRowState.Deleted).OrderBy(x => Convert.ToInt32(x["Timestep"])).ToArray();
                if (rows.Length == 0) return "This result made no sea-level change.";
                DataRow last = rows[rows.Length - 1];
                Func<string, double> n = c => Blank(last[c]) ? 0 : Convert.ToDouble(last[c]);
                return "This result: " + Convert.ToString(last["Scenario"]) + " at " + Convert.ToString(last["Site"]) + ", accretion " + F(n("AccretionMm"), "0.0") + " mm a year. By " +
                       Convert.ToString(last["Timestep"]) + " the sea rose " + F(n("RiseCm"), "0") + " cm (" + F(n("NetCm"), "0") + " cm net of accretion), and " +
                       F(rows.Sum(x => Blank(x["PlacedWater"]) ? 0 : Convert.ToDouble(x["PlacedWater"])), "0.0") + " km2 of marsh became water and " +
                       F(rows.Sum(x => Blank(x["PlacedBarren"]) ? 0 : Convert.ToDouble(x["PlacedBarren"])), "0.0") + " km2 shore" +
                       (o.GetData().Columns.Contains("PlacedSalt") && rows.Any(x => !Blank(x["PlacedSalt"]))
                        ? "; " + F(rows.Sum(x => Blank(x["PlacedSalt"]) ? 0 : Convert.ToDouble(x["PlacedSalt"])) + rows.Sum(x => Blank(x["PlacedFresh"]) ? 0 : Convert.ToDouble(x["PlacedFresh"])), "0.0") +
                          " km2 of dry land and swamp forest became marsh" +
                          (o.GetData().Columns.Contains("MigrationLagMm") && !Blank(last["MigrationLagMm"]) ? " (migration lag " + F(n("MigrationLagMm"), "0.0") + " mm a year)." : ".") : ".");
            }
            catch (Exception) { return ""; }
        }
    }
}
