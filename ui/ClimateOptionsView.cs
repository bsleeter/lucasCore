// =============================================================================
// ClimateOptionsView.cs - the Climate Options page of a Build: the historical climate effects as radio choices
// =============================================================================
// Single-row sheet lucasCore_ClimateOptions. The LOCA2 run that drives projections is no longer chosen here (its columns are kept,
// hidden, for older libraries): a Projection Climate scenario (stage 11, ProjectionClimateView) chooses it on the Build's result, using
// the effects chosen on this page.
// =============================================================================
using System;
using System.Drawing;
using System.Windows.Forms;
using SyncroSim.Core;

namespace lucasCoreUI
{
    public class ClimateOptionsView : LucasView
    {
        protected override string SheetName { get { return "lucasCore_ClimateOptions"; } }

        private readonly Choice m_forest = new Choice("ForestGrowthModel", 3);
        private readonly Choice m_nonForest = new Choice("NonForestGrowthModel", 3);
        private readonly Choice m_decomp = new Choice("DecompositionModel", 2);
        private readonly Choice m_wetland = new Choice("WetlandGrowthModel", 3);
        private readonly Choice m_prism = new Choice("PrismGrid", 1);
        private readonly Choice m_co2 = new Choice("Co2Series", 0);   // 0 = blank: each Projection Climate scenario's own choice
        // Climate response draws in the run (uncertainty plan, work package 5; src/climate.R climate_draws)
        private readonly TextBox m_draws = Box(60);
        private readonly Label m_drawNote = new Label { AutoSize = true, MaximumSize = new Size(620, 0), ForeColor = Color.Firebrick, Margin = new Padding(22, 0, 3, 3) };

        private static readonly string[] Q10Cols = { "LitterQ10", "DeadWoodQ10", "SoilQ10" };
        private static readonly string[] Q10Names = { "Litter and duff:", "Dead wood and roots:", "Soil:" };
        private static readonly string[] Q10Notes = {
            "blank = 2.65 (CBM: the aboveground very fast and slow pools)",
            "blank = 2.0 (CBM: down wood, snags, coarse and fine root litter)",
            "blank = 1, no response (CBM: the belowground slow pool)" };
        private readonly TextBox[] m_q10 = { Box(60), Box(60), Box(60) };
        private readonly Label m_q10Note = new Label { AutoSize = true, MaximumSize = new Size(620, 0), ForeColor = Color.Firebrick, Margin = new Padding(22, 0, 3, 3) };

        public ClimateOptionsView()
        {
            this.SuspendLayout();
            var hist = Column();
            hist.Controls.Add(Note("Year-to-year multipliers from PRISM, relative to each cell's 1991-2020 normal (1 = the climate the curves were fitted to)."));
            hist.Controls.Add(ChoiceRow("PRISM grid:", m_prism, new[] { 1, 2 }, new[] { "800 m (default)", "4 km" }));
            hist.Controls.Add(Wrapped("The PRISM grid the Build reads: the yearly climate here, and the ecodivision normals of the growth curves and decay rates. 800 m follows terrain more closely; 4 km is what every Build before lucasCore 1.9 read. The PRISM folder must hold the grid chosen (Data Download, PRISM).", 640));
            hist.Controls.Add(ChoiceRow("Forest growth:", m_forest, new[] { 1, 2, 3 }, new[] { "None", "NCEAS NPP", "Tree ring (default)" }));
            hist.Controls.Add(Wrapped("Tree ring: growth responds to this year's and last year's precipitation and to temperature, fitted to 1,288 ITRDB chronologies by ecodivision. NCEAS NPP: the year's productivity over the normal's, from the relations of productivity to yearly temperature and precipitation of Del Grosso and others (2008); it swings about twice as much from year to year. (Earlier versions called it Miami NPP; the method is the same.)", 640));
            hist.Controls.Add(ChoiceRow("Non-forest growth:", m_nonForest, new[] { 1, 2, 3 }, new[] { "None", "NCEAS NPP", "RAP fit (default)" }));
            hist.Controls.Add(Wrapped("RAP fit: grass and shrub growth responds to the water year's rain by season (more strongly where it is dry), last year's rain and temperature, fitted to RAP NPP 1986-2023 at the grass and shrub sample windows by ecodivision and scaled to about three quarters of the variation RAP observes. NCEAS NPP swings 1.0-2.4 times that variation and beats a constant in a quarter of windows or fewer; the RAP fit beats it in 57-69%.", 640));
            hist.Controls.Add(ChoiceRow("Wetland growth:", m_wetland, new[] { 1, 2, 3, 4 }, new[] { "None", "NCEAS NPP", "Temperature (default)", "Temperature and NCEAS NPP" }));
            hist.Controls.Add(Wrapped("Emergent marsh. Temperature: growth follows temperature alone, about 4% more per degree C (marsh is watered by tides, rivers and groundwater, so rain is a poor guide). Temperature and NCEAS NPP keeps that for marsh that starts as estuarine (tidal) and gives inland marsh NCEAS NPP, the smaller of its temperature and precipitation terms, which swings much more from year to year. Forested wetlands grow as forest and take the forest choice.", 640));
            hist.Controls.Add(ChoiceRow("Decomposition:", m_decomp, new[] { 1, 2 }, new[] { "None", "Q10 (default)" }));
            AddGroup(Group("Climate effects", hist));

            // the Q10 base values (src/shared.R read_dom_parameters, DOM_Q10_SETTINGS): blank = the Dead Organic Matter Parameters table
            var q = Column();
            q.Controls.Add(Wrapped("A Q10 is how much faster a dead pool decays when it is 10 degrees C warmer: 2 doubles the rate, 1 is no response. The Build uses it twice: to set each pool's decay rate at the ecodivision's mean temperature (the decay calibration is fitted on top of that), and for the year-to-year response chosen above. The values are CBM-CFS3's, which gives no error for them; published values for decomposition run from about 1.4 to 3. Leave a box blank to keep the value in Carbon Assumptions > Dead Organic Matter Parameters.", 620));
            for (int i = 0; i < Q10Cols.Length; i++)
            {
                var r = Row(); var cap = Caption(Q10Names[i]); cap.Width = 190; cap.AutoSize = false; cap.Height = 22;
                r.Controls.Add(cap); r.Controls.Add(m_q10[i]); r.Controls.Add(Caption(Q10Notes[i])); q.Controls.Add(r);
                int k = i;
                m_q10[i].Validated += (o, e) =>
                {
                    if (Refreshing) return; string t = m_q10[k].Text.Trim(); double v; m_q10Note.Text = "";
                    if (t.Length == 0) Write(Q10Cols[k], DBNull.Value);
                    else if (double.TryParse(t, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.CurrentCulture, out v) && v >= 1 && v <= 5) Write(Q10Cols[k], v);
                    else m_q10Note.Text = "A Q10 must be a number from 1 to 5; the entry was put back.";
                    RefreshControls();
                };
            }
            q.Controls.Add(m_q10Note);
            q.Controls.Add(Wrapped("Soil: CBM-CFS3 gives the soil pool no temperature response, so upland soil decays at the same rate everywhere and in every year, while forested wetland soil already has a Q10 of 2.0 for its yearly response (Wetland Methane). With a soil Q10 above 1 here, upland soil decays more slowly in cold ecodivisions and its CO2 release follows each year's temperature. Changing any of these runs Carbon Flows, the spin-up and the stock maps again. To compare values, make each a member on the Ensemble page: its set Decomposition response adds a low and a high Q10 and a soil that responds.", 620));
            AddGroup(Group("Decomposition Q10", q));

            var dr = Column();
            var drow = Row(); drow.Controls.Add(Caption("Climate response draws in the run:")); drow.Controls.Add(m_draws); drow.Controls.Add(Caption("blank = none (the package default); a whole number from 1 to 100"));
            dr.Controls.Add(drow);
            dr.Controls.Add(Wrapped("With a number here, each iteration of a run uses its own draw of the fitted coefficients: iteration 1 uses draw 1, iteration 2 draw 2, and the iteration after the last draw the package's own. It acts on forest growth set to Tree ring and on non-forest growth set to RAP fit. A draw of the tree-ring coefficients resamples the tree-ring sites of each ecodivision and pools them again; a draw of the RAP fit resamples the grass and shrub sample windows of each ecodivision and fits them again. The spread between draws is the standard error of the coefficients: about 5 to 15 percent of the tree-ring precipitation response in most ecodivisions, and wider for the RAP fit where an ecodivision has few windows. The package holds 20 draws of each. The Build and each Projection Climate scenario then write one set of growth maps per draw.", 620));
            dr.Controls.Add(Wrapped("This is how well each response is known, not whether it is the right model. To compare the methods themselves (Tree ring or RAP fit, NCEAS NPP, None), make each a member on the Ensemble page: its set Climate response adds them. The Q10 values have no draws. With FIA draws or non-forest draws in the run also set, give the same number in each.", 620));
            dr.Controls.Add(m_drawNote);
            AddGroup(Group("Climate response draws", dr));
            m_draws.Validated += (o, e) =>
            {
                if (Refreshing) return; string t = m_draws.Text.Trim(); int v; m_drawNote.Text = "";
                if (t.Length == 0) Write("ResponseDraws", DBNull.Value);
                else if (int.TryParse(t, out v) && v >= 1 && v <= 100) Write("ResponseDraws", v);
                else m_drawNote.Text = "The number of draws must be a whole number from 1 to 100; the entry was put back.";
                RefreshControls();
            };

            var proj = Column();
            proj.Controls.Add(Note("The same effects apply in projections. The climate that drives a projection, a LOCA2 scenario, climate model and replicate, is chosen in a Projection Climate scenario that depends on this Build's result (stage 11, Projection > Climate), so one Build serves any number of climate futures."));
            // the first choice is a blank, not a value, so the buttons are made here (Option writes its number)
            var cr = Row(); var ccap = Caption("CO2 fertilization:"); ccap.Width = 120; ccap.AutoSize = false; ccap.Height = 22; cr.Controls.Add(ccap);
            string[] cn = { "As each Projection Climate scenario chooses (default)", "None", "Low", "Central", "High" };
            for (int i = 0; i < cn.Length; i++)
            {
                int val = i; var rb = new RadioButton { Text = cn[i], Tag = val, AutoSize = true, Margin = new Padding(3, 3, 18, 3) };
                rb.CheckedChanged += (s, e) => { if (!Refreshing && rb.Checked) { Write("Co2Series", val == 0 ? (object)DBNull.Value : val); RefreshControls(); } };
                m_co2.Buttons.Add(rb); cr.Controls.Add(rb);
            }
            proj.Controls.Add(cr);
            proj.Controls.Add(Wrapped("How much growth gains from rising CO2 in projections (it does not act in the historical years). It is normally chosen on the Climate page of each Projection Climate scenario, where Central is the default. A choice here is this Build's own and is used by every Projection Climate scenario built on this Build's result, in place of the choice on that scenario's page, with the chosen series' default betas. That is how a member on the Ensemble page carries a low, a high or no CO2 response. A Build that differs only in this runs no Build stage again.", 620));
            AddGroup(Group("Projection climate", proj));
            EndGroups();
            this.ResumeLayout(false);
        }

        private FlowLayoutPanel ChoiceRow(string caption, Choice c, int[] values, string[] names)
        {
            var r = Row();
            var cap = Caption(caption); cap.Width = 120; cap.AutoSize = false; cap.Height = 22;
            r.Controls.Add(cap);
            for (int i = 0; i < values.Length; i++) r.Controls.Add(Option(c, values[i], names[i]));
            return r;
        }

        protected override void ShowData()
        {
            ShowChoice(m_prism); ShowChoice(m_forest); ShowChoice(m_nonForest); ShowChoice(m_wetland); ShowChoice(m_decomp); ShowChoice(m_co2);
            for (int i = 0; i < Q10Cols.Length; i++) if (!m_q10[i].Focused) { object v = Value(Q10Cols[i]); m_q10[i].Text = v == DBNull.Value ? "" : Convert.ToDouble(v).ToString("0.##"); }
            if (!m_draws.Focused) { object d = Value("ResponseDraws"); m_draws.Text = d == DBNull.Value ? "" : Convert.ToInt32(d).ToString(); }
        }
    }
}
