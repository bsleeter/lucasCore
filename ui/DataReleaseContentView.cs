// =============================================================================
// DataReleaseContentView.cs - the What to Include page (stage 17): how much of the runs a data release holds
// =============================================================================
// Single-row sheet lucasCore_DataReleaseContent. A run of many iterations has gigabytes of tables and maps for each iteration, and the
// library backup holds them all again, so the page chooses: tables as a summary across the iterations, as every iteration, or both;
// which strata the tables keep; which maps are written and for which iterations; and what the backup holds. Every choice has a
// default that a blank stands for (src/release.R, rl_content), and the release's records say what was chosen.
// =============================================================================
using System;
using System.Collections.Generic;
using System.Data;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;
using SyncroSim.Core;

namespace lucasCoreUI
{
    public class DataReleaseContentView : LucasView
    {
        protected override string SheetName { get { return "lucasCore_DataReleaseContent"; } }

        private readonly Choice m_tables = new Choice("Tables", 1);
        private readonly Choice m_archive = new Choice("Archive", 1);
        private readonly TextBox m_low = Box(50), m_high = Box(50);
        private readonly TextBox m_iterations = new TextBox { Width = 160, Margin = new Padding(3, 3, 12, 3) };
        private readonly Label m_stateTables = Note(""), m_stateMaps = Note("");
        private readonly List<KeyValuePair<ComboBox, string>> m_lists = new List<KeyValuePair<ComboBox, string>>();
        private static readonly string[] PER_ITERATION = { "None", "The iterations listed", "Every iteration" };
        private static readonly string[] YES_NO = { "Yes", "No" };

        private class Item { public int Value; public string Text; public override string ToString() { return Text; } }

        // a drop-down for an Integer list column: the items are the column's values 1, 2, 3 in order; a blank shows the default
        private ComboBox Pick(string column, string[] items, int dflt, int width)
        {
            var cb = List(width); cb.Tag = dflt;
            for (int i = 0; i < items.Length; i++) cb.Items.Add(new Item { Value = i + 1, Text = items[i] });
            cb.SelectionChangeCommitted += (s, e) => { var it = cb.SelectedItem as Item; if (it == null || Refreshing) return; Write(column, it.Value); RefreshControls(); };
            m_lists.Add(new KeyValuePair<ComboBox, string>(cb, column));
            return cb;
        }

        public DataReleaseContentView()
        {
            this.SuspendLayout();
            AddGroup(Group("What this page is for", Note("A run of many iterations has gigabytes of tables and maps for each iteration, and a backup of the library holds them all again. Choose here how much of that a release holds. Every choice starts at the smaller one, and the release's metadata records say what was chosen: which iterations, how the summary was made, and what the backup holds.")));

            var t = Column();
            t.Controls.Add(Option(m_tables, 1, "A summary across the iterations"));
            t.Controls.Add(Wrapped("One row for each year, stratum, class and group, with the mean, minimum and maximum of the iterations and two percentiles. An iteration with nothing in a row counts as zero.", 600));
            t.Controls.Add(Option(m_tables, 2, "Every iteration"));
            t.Controls.Add(Wrapped("ST-Sim's tables as they are, a row for each iteration. For a run of 11 iterations this is several gigabytes of carbon stocks and flows.", 600));
            t.Controls.Add(Option(m_tables, 3, "Both"));
            var p = Row(); p.Margin = new Padding(0, 8, 0, 0);
            p.Controls.Add(Caption("Percentiles of the summary")); p.Controls.Add(m_low); p.Controls.Add(Caption("and")); p.Controls.Add(m_high);
            t.Controls.Add(p);
            t.Controls.Add(Note("Blank = 10 and 90. With few iterations the percentiles are coarse: with 11, the 10th and 90th are the second lowest and second highest values. They describe the spread of the iterations and are not confidence intervals."));
            var st = Row(); st.Margin = new Padding(0, 8, 0, 0);
            st.Controls.Add(Caption("Strata in the tables")); st.Controls.Add(Pick("TableStrata", new[] { "All three strata", "Primary and secondary", "Primary only", "None (the whole study area)" }, 1, 240));
            t.Controls.Add(st);
            t.Controls.Add(Note("The carbon tables have a row for each combination of the three strata, state class and group. Leaving a stratum out adds its rows together and makes the tables much smaller. The wood products and carbon capacity tables are small and are always written whole."));
            t.Controls.Add(m_stateTables);
            AddGroup(Group("Tables", t));

            var m = Column();
            m.Controls.Add(Note("Average carbon maps are the mean of the iterations and are one map a year. The others are one map a year for each iteration, so choose the iterations to write."));
            var f = Form();
            FormRow(f, "Average carbon stocks", Pick("MapCarbon", YES_NO, 1, 180), "One zip for each stock group.");
            FormRow(f, "Average carbon flows", Pick("MapFlow", YES_NO, 1, 180), "One zip for each flow group.");
            FormRow(f, "State class", Pick("MapStateClass", PER_ITERATION, 2, 180), "");
            FormRow(f, "Age", Pick("MapAge", PER_ITERATION, 2, 180), "");
            FormRow(f, "Transitions", Pick("MapTransition", PER_ITERATION, 2, 180), "One zip for each transition group.");
            FormRow(f, "Carbon stocks of an iteration", Pick("MapStock", PER_ITERATION, 2, 180), "Only a run that kept them has these.");
            FormRow(f, "Iterations to map", m_iterations, "Numbers separated by commas, such as 1, 5, 11. Blank = 1.");
            FormRow(f, "Groups with nothing in them", Pick("MapEmptyGroups", new[] { "Left out", "Written" }, 1, 180), "A transition group that never happened in a run has maps of nothing but zeros.");
            m.Controls.Add(f);
            m.Controls.Add(Note("The years mapped are set on the Data Release page (Maps every)."));
            m.Controls.Add(m_stateMaps);
            AddGroup(Group("Maps", m));

            var a = Column();
            a.Controls.Add(Option(m_archive, 1, "The model, ready to run"));
            a.Controls.Add(Wrapped("A copy of the library without the results of the runs, their figures and wood products: the Build, the Projection Setup and climate results and every scenario, so that anyone can run the simulations again. Small.", 600));
            a.Controls.Add(Option(m_archive, 2, "The whole library"));
            a.Controls.Add(Wrapped("Everything, with every iteration of every run. Tens of gigabytes for a library holding several runs; a backup over 25 GB is cut into parts, because ScienceBase takes no file over 30 GB.", 600));
            a.Controls.Add(Option(m_archive, 3, "None"));
            a.Controls.Add(Wrapped("The release holds data and records only. The records then say the library is available on request.", 600));
            AddGroup(Group("Library backup", a));
            EndGroups();

            BindNumber(m_low, () => Sheet, "PercentileLow", false);
            BindNumber(m_high, () => Sheet, "PercentileHigh", false);
            m_iterations.Validated += (s, e) => { if (Refreshing) return; string v = m_iterations.Text.Trim(); Write("MapIterations", v.Length == 0 ? (object)DBNull.Value : v); RefreshControls(); };
            this.ResumeLayout(false);
        }

        public override void LoadDataFeed(DataFeed dataFeed) { base.LoadDataFeed(dataFeed); RefreshControls(); }

        // the iterations a text names, or null when it is not a list of whole numbers of 1 or more
        private static List<int> Iterations(string text)
        {
            var o = new List<int>();
            foreach (string part in text.Split(new[] { ',', ';', ' ' }, StringSplitOptions.RemoveEmptyEntries))
            {
                int n; if (!int.TryParse(part, out n) || n < 1) return null;
                if (!o.Contains(n)) o.Add(n);
            }
            return o;
        }

        protected override void ShowData()
        {
            ShowChoice(m_tables); ShowChoice(m_archive);
            if (!m_low.Focused) m_low.Text = Show(Value("PercentileLow"));
            if (!m_high.Focused) m_high.Text = Show(Value("PercentileHigh"));
            if (!m_iterations.Focused) m_iterations.Text = Show(Value("MapIterations"));
            foreach (var kv in m_lists)
            {
                int v = IntValue(kv.Value, (int)kv.Key.Tag);
                kv.Key.SelectedIndex = v >= 1 && v <= kv.Key.Items.Count ? v - 1 : (int)kv.Key.Tag - 1;
            }
            bool summary = IntValue("Tables", 1) != 2;
            m_low.Enabled = summary; m_high.Enabled = summary;
            object lo = Value("PercentileLow"), hi = Value("PercentileHigh");
            double l = lo == DBNull.Value ? 10 : Convert.ToDouble(lo), h = hi == DBNull.Value ? 90 : Convert.ToDouble(hi);
            m_stateTables.ForeColor = l >= h ? Color.Firebrick : SystemColors.GrayText;
            m_stateTables.Text = l >= h ? "The lower percentile must be below the upper one." : "";
            string text = Show(Value("MapIterations")); List<int> its = Iterations(text.Length == 0 ? "1" : text);
            bool listed = new[] { "MapStateClass", "MapAge", "MapTransition", "MapStock" }.Any(c => IntValue(c, 2) == 2);
            m_iterations.Enabled = listed;
            m_stateMaps.ForeColor = its == null ? Color.Firebrick : SystemColors.GrayText;
            m_stateMaps.Text = its == null ? "Iterations to map: write whole numbers separated by commas, such as 1, 5, 11."
                : listed ? string.Format("Maps of an iteration are written for iteration{0} {1}. An iteration a run does not have is skipped and named in the run log.", its.Count == 1 ? "" : "s", string.Join(", ", its)) : "";
        }
    }
}
