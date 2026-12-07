// =============================================================================
// BuildOptionsView.cs - the Build Options page: model grid, historical period, strata, land cover and growth, in framed groups
// =============================================================================
// Single-row sheet lucasCore_BuildOptions. The projection end year is no longer set here (its column is kept, hidden, for older
// libraries): it is in Projection > Run Settings, and the climate of the projection years comes from a Projection Climate scenario
// (stage 11). Spatial multiprocessing: a tile count and strata level that stage 1 turns into the Build result's tile mask. Text fields and
// the forest type list use SyncroSim's bindings; the strata and tile lists are set by hand because they write
// blanks (the default sources). The page wraps to the window and scrolls (Fit, in LucasView.cs).
// Rebuild every stage, at the top, is the one field of another sheet (lucasCore_BuildReuse, read by src/resume.R): it is a sheet of its
// own so that a library needs no update, and it is reached through the scenario, not this page's feed (user 2026-11-20).
// Built by tools/build_ui.ps1 into lucasCoreUI.dll.
// =============================================================================
using System;
using System.Collections.Generic;
using System.Data;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;
using SyncroSim.Core;
using SyncroSim.Core.Forms;

namespace lucasCoreUI
{
    public class BuildOptionsView : DataFeedView
    {
        private const string SHEET = "lucasCore_BuildOptions";
        private const string SOURCES = "lucasCore_StratumSource";
        private const string REUSE = "lucasCore_BuildReuse";
        private const string TUNITS = "lucasCore_TertiaryUnit";
        private const string TLIST = "stsim_TertiaryStratum";
        private const string ULIST = "stsim_SecondaryStratum";
        private const double OFFSET = 1e8;

        private class Item
        {
            public object Value { get; set; }
            public string Name { get; set; }
            public override string ToString() { return Name; }
        }

        private readonly TextBox m_resolution = new TextBox();
        private readonly TextBox m_start = new TextBox();
        private readonly TextBox m_end = new TextBox();
        private readonly ComboBox m_secondary = new ComboBox();
        private readonly ComboBox m_tertiary = new ComboBox();
        private readonly ComboBox m_forest = new ComboBox();
        private readonly ComboBox m_resample = new ComboBox();
        private readonly ComboBox m_age = new ComboBox();
        private readonly ComboBox m_site = new ComboBox();
        private readonly ComboBox m_grassShrub = new ComboBox();
        private readonly ComboBox m_tidal = new ComboBox();
        private readonly ComboBox m_crop = new ComboBox();
        private readonly CheckBox m_tiled = new CheckBox { Text = "Split runs into tiles:", AutoSize = true, Margin = new Padding(3, 5, 6, 3) };
        private readonly TextBox m_tiles = new TextBox();
        private readonly ComboBox m_tileLevel = new ComboBox();
        private const string GRID = "Grid: blocks of equal land cells";
        private readonly Label m_tileState = new Label { AutoSize = true, MaximumSize = new Size(680, 0), ForeColor = SystemColors.GrayText, Margin = new Padding(3, 3, 3, 3) };
        private readonly CheckBox m_rebuild = new CheckBox { Text = "Rebuild every stage", AutoSize = true, Margin = new Padding(3, 5, 6, 3) };
        // the tertiary units (user 2026-12-04): the units of the tertiary source in the study area's states, ticked and saved with Update
        private readonly CheckedListBox m_tlist = new CheckedListBox { CheckOnClick = true, IntegralHeight = false, Width = 560, Height = 200, Margin = new Padding(3, 3, 3, 3) };
        private readonly Button m_tall = new Button { Text = "Tick all", AutoSize = true };
        private readonly Button m_tnone = new Button { Text = "Untick all", AutoSize = true };
        private readonly Button m_tupdate = new Button { Text = "Update", AutoSize = true };
        private readonly Label m_tstate = new Label { AutoSize = true, MaximumSize = new Size(640, 0), Margin = new Padding(3, 3, 3, 3) };
        private class TUnit
        {
            public int Key; public long Id; public string Name; public string Short; public bool Fill; public bool Several;
            public override string ToString() { return (Several ? Name : Short) + (Fill ? "  (cells of units not ticked; always used)" : ""); }
        }
        private List<TUnit> m_tunits = new List<TUnit>();
        private string m_tsig = null;      // the slot and study area the list was made for
        private bool m_tdirty;              // ticks changed since the list was shown
        private static Dictionary<long, string> s_states;                       // defaults/strata/unit-states.csv: Id -> "37;51" or "*"
        private static Dictionary<string, KeyValuePair<List<string>, string>> s_stacks;   // presets.csv: a stack's members and its rest source
        private readonly TableLayoutPanel m_root = new TableLayoutPanel();
        private readonly Panel m_scroll = new Panel { Dock = DockStyle.Fill, AutoScroll = true };   // the page scrolls here (see LucasView)
        private bool m_refreshing;

        public BuildOptionsView() { BuildUi(); }

        // ---- layout ---------------------------------------------------------------------------------------------------------
        private static Label Caption(string text) { return new Label { Text = text, AutoSize = true, Anchor = AnchorStyles.Left, Margin = new Padding(3, 7, 6, 3) }; }
        private static Label Note(string text) { return new Label { Text = text, AutoSize = true, MaximumSize = new Size(640, 0), ForeColor = SystemColors.GrayText, Anchor = AnchorStyles.Left, Margin = new Padding(3, 7, 3, 3) }; }
        private static TextBox Number(TextBox t, int width) { t.Width = width; t.TextAlign = HorizontalAlignment.Right; t.Anchor = AnchorStyles.Left; t.Margin = new Padding(3, 3, 12, 3); return t; }

        // a framed group: a flowing row of fields, then any long notes each on a row of their own (a wrapped note inside the flowing
        // row did not give the row its wrapped height, and was cut off)
        private static GroupBox Group(string title, out FlowLayoutPanel row, params Control[] below)
        {
            var gb = new GroupBox { Text = title, Dock = DockStyle.Top, AutoSize = true, AutoSizeMode = System.Windows.Forms.AutoSizeMode.GrowAndShrink, Padding = new Padding(10, 6, 10, 8), Margin = new Padding(3, 3, 3, 8) };
            var col = new TableLayoutPanel { Dock = DockStyle.Top, AutoSize = true, AutoSizeMode = System.Windows.Forms.AutoSizeMode.GrowAndShrink, ColumnCount = 1 };
            col.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            row = new FlowLayoutPanel { AutoSize = true, WrapContents = true, FlowDirection = FlowDirection.LeftToRight, Margin = new Padding(0) };
            col.RowStyles.Add(new RowStyle(SizeType.AutoSize)); col.Controls.Add(row);
            foreach (Control c in below) { col.RowStyles.Add(new RowStyle(SizeType.AutoSize)); col.Controls.Add(c); }
            gb.Controls.Add(col);
            return gb;
        }

        private void BuildUi()
        {
            this.SuspendLayout();
            m_root.Dock = DockStyle.Top; m_root.ColumnCount = 1; m_root.Padding = new Padding(8); m_root.AutoSize = true; m_root.AutoSizeMode = System.Windows.Forms.AutoSizeMode.GrowAndShrink;
            m_root.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            Fit.Attach(m_scroll);
            FlowLayoutPanel r;

            GroupBox gReuse = Group("Running the Build again", out r,
                Note("A Build that is run again copies the stages that would give the same result from the scenario's earlier results, failed ones included, or from another Build scenario's results, and runs only the rest: Build Results > Build Stages lists which ran. Tick this to run every stage whatever the earlier results hold, and untick it afterwards."));
            r.Controls.Add(m_rebuild);
            m_rebuild.CheckedChanged += (s, e) => { if (m_refreshing) return; DataSheet ds = Reuse; if (ds != null) ds.SetSingleRowData("Rebuild", m_rebuild.Checked ? 2 : 1); };

            GroupBox gGrid = Group("Model grid", out r, Note("1000 = 1 km. Finer cells take longer: a 150 m pyrome runs about 12 minutes per simulated year."));
            r.Controls.Add(Caption("Cell size (m):")); r.Controls.Add(Number(m_resolution, 70));

            GroupBox gHist = Group("Historical period", out r,
                Note("Land use, disturbance and climate are taken from these years' data. Projections start the year after the end year; their end year is set in Projection > Run Settings, and their climate in a Projection Climate scenario."));
            r.Controls.Add(Caption("Start year:")); r.Controls.Add(Number(m_start, 60));
            r.Controls.Add(Caption("End year:")); r.Controls.Add(Number(m_end, 60));

            var tButtons = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0) };
            tButtons.Controls.Add(m_tall); tButtons.Controls.Add(m_tnone); tButtons.Controls.Add(m_tupdate);
            GroupBox gStrata = Group("Strata", out r, Note("Primary strata are always the FIA ecodivisions."),
                Note("Land Manager and Land Designation are made of several sources. Land Manager names each cell's National Park Service unit, wildlife refuge, national forest, military installation or tribal land, in that order where boundaries overlap, and gives all other land its federal owner class. Land Designation names its wilderness, else its BLM monument, conservation area or wilderness study area. Used together (Land Manager as secondary, Land Designation as tertiary) every cell carries both, so a park's wilderness and the rest of the park are told apart while the park stays whole."),
                Note("Tertiary units: the units of the tertiary source (each source of a stack) in the study area's states. Tick the ones this Build keeps as strata and press Update, which saves the ticks and adds the units to the library's Tertiary Stratum list. A unit not ticked is not a stratum: its cells take the next source of a stack, else the source's fill unit. Update is needed before the Build runs: the Build checks the list but does not add to it, because a run started from Studio uses Studio's copy of the list, and units added behind it are not seen until the library is refreshed (the run then records every cell under tertiary stratum 0)."),
                m_tlist, tButtons, m_tstate);
            r.Controls.Add(Caption("Secondary:")); r.Controls.Add(List(m_secondary, 200));
            r.Controls.Add(Caption("Tertiary:")); r.Controls.Add(List(m_tertiary, 200));
            m_secondary.SelectionChangeCommitted += (s, e) => WriteSource(m_secondary, "SecondarySourceId");
            m_tertiary.SelectionChangeCommitted += (s, e) => { WriteSource(m_tertiary, "TertiarySourceId"); ClearTicksForNewSource(); };
            m_tlist.ItemCheck += (s, e) => {
                if (m_refreshing) return;
                TUnit u = m_tlist.Items[e.Index] as TUnit; if (u != null && u.Fill) { e.NewValue = CheckState.Checked; return; }
                m_tdirty = true; this.BeginInvoke((Action)(() => TertiaryState())); };
            m_tall.Click += (s, e) => TickAll(true);
            m_tnone.Click += (s, e) => TickAll(false);
            m_tupdate.Click += (s, e) => UpdateTertiary();

            GroupBox gTiles = Group("Spatial multiprocessing", out r, m_tileState,
                Note("ST-Sim runs the tiles of a spatial run in parallel and merges them. Stage 1 writes the tile map into the Build result, so the historical run and every projection on this Build are split the same way (a projection can set its own in Run Settings). Units are packed into tiles of about equal area, largest first, so no unit is split. A projection target must not be split between tiles, so every Target group uses this strata level. Tiled runs also need Library > Properties > Multiprocessing on, with about as many jobs as tiles. A run cannot finish before its largest unit, so more tiles than 1 / that unit's share of the land only add jobs. A change takes effect the next time the Build runs."));
            r.Controls.Add(m_tiled); r.Controls.Add(Number(m_tiles, 50)); r.Controls.Add(Caption("tiles of")); r.Controls.Add(List(m_tileLevel, 240));
            // ticked = automatic (0: stage 1 picks the number); a typed number wins; "auto" or an empty box while ticked = automatic again
            m_tiled.CheckedChanged += (s, e) => { if (m_refreshing) return; Sheet.SetSingleRowData("SpatialTiles", m_tiled.Checked ? (object)0 : DBNull.Value); RefreshControls(); };
            m_tiles.Validated += (s, e) => { if (m_refreshing) return; int n; string v = m_tiles.Text.Trim();
                if (v.Length == 0 || v.Equals("auto", StringComparison.OrdinalIgnoreCase)) Sheet.SetSingleRowData("SpatialTiles", m_tiled.Checked ? (object)0 : DBNull.Value);
                else if (int.TryParse(v, out n) && n >= 0) Sheet.SetSingleRowData("SpatialTiles", n);
                RefreshControls(); };
            m_tileLevel.SelectionChangeCommitted += (s, e) => { if (!m_refreshing) Sheet.SetSingleRowData("SpatialTilesStrata", m_tileLevel.SelectedIndex + 1); };
            m_secondary.SelectionChangeCommitted += (s, e) => TileLevelNames();
            m_tertiary.SelectionChangeCommitted += (s, e) => TileLevelNames();

            GroupBox gCover = Group("Land cover", out r,
                Note("Resampling: Modal gives each cell its most common 30 m Annual NLCD class; it under-counts minority classes (in P26 it keeps a third of the developed area) and cells flicker between classes from year to year. Area-matched makes every class's area in each secondary stratum unit equal its 30 m area, year by year, changing cells only where the 30 m totals move; developed land is only added, never removed. State classes and land-use transitions both come from the resampled maps."));
            r.Controls.Add(Caption("Forest type map:")); r.Controls.Add(List(m_forest, 330));
            r.Controls.Add(Caption("Stand age:")); r.Controls.Add(List(m_age, 260));
            r.Controls.Add(Note("The forest type map assigns the forest type of forest cells; other cover comes from NLCD, RCMAP (1985 vegetation state) and C-CAP. LANDFIRE EVT 2016 has no forest type on recently burned, logged or shrub-classed ground: those pixels take the cell's other pixels and else its neighbours, or the USFS forest type group map (Data Sources: USFS Forest Type Groups); in the Northern Sierra either keeps about 95% of forest cells' type. TreeMap (USFS, 30 m) gives every forest pixel an FIA plot: its forest type group, and its stand age moved from the plot's inventory year to the start year. Data Sources: TreeMap Folder, and the FIA DataMart Folder for the plots' COND tables."));
            r.Controls.Add(Caption("Resampling to the grid:")); r.Controls.Add(List(m_resample, 330));

            GroupBox gGrowth = Group("Growth", out r,
                Note("Site productivity scales each forest cell's growth by how productive its land is, on top of the climate multipliers. TreeMap gives every forest pixel an FIA plot and its site class (1 = 225+ ... 7 = 0-19 cubic feet per acre per year). Stage 2 turns each forest type and ecodivision's site classes into growth multipliers (the plots' live carbon over the growth curve at their age: Build Results > Site Productivity), stage 5 maps each cell's share of every class (Site Class Shares), and stage 8 combines them into the cell's multiplier, scales the cell's starting live and dead carbon by it, and writes it as a Site Productivity flow multiplier on forest growth. Older libraries need tools/sync-library.R first, for the Climate and Site Productivity Flow Multiplier Types."));
            r.Controls.Add(Caption("Site productivity:")); r.Controls.Add(List(m_site, 200));
            r.Controls.Add(Note("Grass and shrub productivity does the same for grassland and shrubland cells: each cell's growth is scaled by its RAP herbaceous and shrub NPP (mean of 2014-2023, 30 m pixels RAP sees as mostly trees left out) over its ecodivision and class mean, the value its growth already holds, capped at 0.3-2.5. Stage 8 scales the cell's starting live and dead carbon by it (soil keeps the class mean) and writes it as a Grass and Shrub Productivity flow multiplier on non-forest growth. Data Sources: RAP vegetation NPP v3 Folder (a Data Download for the region fetches it). Older libraries need tools/sync-library.R first, for its Flow Multiplier Type."));
            r.Controls.Add(Caption("Grass and shrub productivity:")); r.Controls.Add(List(m_grassShrub, 200));
            r.Controls.Add(Note("Tidal marsh productivity does the same for estuarine and palustrine emergent wetland: each cell's growth is scaled by its mapped NPP in the USGS tidal marsh map (Woltz et al. 2023, 30 m, 2015) over the map's mean for its ecodivision, so the map sets the pattern within an ecodivision (estuarine growth itself already comes from the map). Cells the map does not cover, such as inland marsh, keep their class growth."));
            r.Controls.Add(Caption("Tidal marsh productivity:")); r.Controls.Add(List(m_tidal, 200));
            r.Controls.Add(Note("Cropland productivity does the same for cropland and pasture: each cell's crops in the Cropland Data Layer (2014-2025) take their county's NASS growth (yields converted with USDA Tech. Bull. 1939 coefficients), fallow counting as no growth; in California, tomatoes, vegetables, orchards and vineyards take the county's growth from the County Agricultural Commissioners' reports, and elsewhere crops NASS does not survey are left out. The cell's growth over its ecodivision and class rate is its multiplier, capped at 0.3-2.5, so each cell grows at its own crops' county rates. Stage 8 scales the cell's starting litter by it and writes it as a Cropland Productivity flow multiplier on agriculture growth, and writes a Crop Harvest multiplier from the same crops' harvested shares. In California a yearly Crop Mix multiplier follows each county's crops and harvested area in the reports, 1985-2020, so years before the Cropland Data Layer grow the crops of their time. Data Sources: Cropland Data Layer Folder (national files, about 2 GB a year). Older libraries need tools/sync-library.R first."));
            r.Controls.Add(Caption("Cropland productivity:")); r.Controls.Add(List(m_crop, 200));

            foreach (GroupBox g in new[] { gReuse, gGrid, gHist, gStrata, gCover, gGrowth, gTiles }) { m_root.RowStyles.Add(new RowStyle(SizeType.AutoSize)); m_root.Controls.Add(g); }

            m_scroll.Controls.Add(m_root); this.Controls.Add(m_scroll);
            this.ResumeLayout(false);
        }

        // the tile level list, named by the strata chosen above
        private void TileLevelNames()
        {
            bool was = m_refreshing; m_refreshing = true;
            try
            {
                int k = m_tileLevel.SelectedIndex;
                m_tileLevel.Items.Clear();
                m_tileLevel.Items.Add("Primary: FIA ecodivisions"); m_tileLevel.Items.Add("Secondary: " + Bare(m_secondary)); m_tileLevel.Items.Add("Tertiary: " + Bare(m_tertiary));
                m_tileLevel.Items.Add(GRID);   // (user 2026-11-21: blocks of equal land cells, whatever the strata)
                m_tileLevel.SelectedIndex = k >= 0 && k < 4 ? k : 1;
            }
            finally { m_refreshing = was; }
            if (!was) RefreshControls();
        }
        private static string Bare(ComboBox c) { return c.SelectedItem == null ? "" : c.SelectedItem.ToString().Replace(" (default)", ""); }

        private static ComboBox List(ComboBox c, int width) { c.DropDownStyle = ComboBoxStyle.DropDownList; c.Width = width; c.Anchor = AnchorStyles.Left; c.Margin = new Padding(3, 3, 12, 3); return c; }

        // ---- data -----------------------------------------------------------------------------------------------------------
        public override void LoadDataFeed(DataFeed dataFeed)
        {
            base.LoadDataFeed(dataFeed);
            // the forest type list is bound: its items carry the column's list values
            m_forest.DisplayMember = "Name"; m_forest.ValueMember = "Value";
            m_forest.DataSource = new List<Item> { new Item { Value = 1, Name = "LANDFIRE EVT (gaps from neighbouring cells)" }, new Item { Value = 4, Name = "LANDFIRE EVT (gaps from USFS forest type groups)" }, new Item { Value = 2, Name = "USFS forest type groups" }, new Item { Value = 3, Name = "TreeMap (FIA plots) (default)" } };
            this.SetComboBoxBinding(m_forest, "ForestTypeMap");
            m_age.DisplayMember = "Name"; m_age.ValueMember = "Value";
            m_age.DataSource = new List<Item> { new Item { Value = 1, Name = "NASA CMS Forest Age 1990" }, new Item { Value = 2, Name = "TreeMap (FIA plot stand age) (default)" } };
            this.SetComboBoxBinding(m_age, "StandAgeSource");
            m_site.DisplayMember = "Name"; m_site.ValueMember = "Value";
            m_site.DataSource = new List<Item> { new Item { Value = 1, Name = "None" }, new Item { Value = 2, Name = "TreeMap site class (default)" } };
            this.SetComboBoxBinding(m_site, "SiteProductivity");
            m_grassShrub.DisplayMember = "Name"; m_grassShrub.ValueMember = "Value";
            m_grassShrub.DataSource = new List<Item> { new Item { Value = 1, Name = "None" }, new Item { Value = 2, Name = "RAP NPP (2014-2023)" } };
            this.SetComboBoxBinding(m_grassShrub, "GrassShrubProductivity");
            m_tidal.DisplayMember = "Name"; m_tidal.ValueMember = "Value";
            m_tidal.DataSource = new List<Item> { new Item { Value = 1, Name = "None" }, new Item { Value = 2, Name = "USGS tidal marsh NPP (2015)" } };
            this.SetComboBoxBinding(m_tidal, "TidalMarshProductivity");
            m_crop.DisplayMember = "Name"; m_crop.ValueMember = "Value";
            m_crop.DataSource = new List<Item> { new Item { Value = 1, Name = "None" }, new Item { Value = 2, Name = "CDL x NASS (2014-2025)" } };
            this.SetComboBoxBinding(m_crop, "CropProductivity");
            m_resample.DisplayMember = "Name"; m_resample.ValueMember = "Value";
            m_resample.DataSource = new List<Item> { new Item { Value = 1, Name = "Modal (most common 30 m class)" }, new Item { Value = 2, Name = "Area-matched (30 m class areas per secondary unit) (default)" } };
            this.SetComboBoxBinding(m_resample, "LandCoverResampling");
            this.SetTextBoxBinding(m_resolution, "Resolution");
            this.SetTextBoxBinding(m_start, "StartYear");
            this.SetTextBoxBinding(m_end, "EndYear");
            // the strata lists: Stratum Sources, plus a blank for the default source (read when the page opens)
            DataTable src = this.DataFeed.Project.GetDataSheet(SOURCES).GetData();
            List<Item> items = src.Rows.Cast<DataRow>().Where(x => x.RowState != DataRowState.Deleted && x["Number"] != DBNull.Value)
                .OrderBy(x => Convert.ToInt32(x["Number"])).Select(x => new Item { Value = Convert.ToInt32(x["StratumSourceId"]), Name = Convert.ToString(x["Name"]) }).ToList();
            FillSources(m_secondary, items, "States (default)");
            FillSources(m_tertiary, items, "Federal Lands (default)");
            RefreshControls(); TileLevelNames();
            RefreshControls();
        }

        private static void FillSources(ComboBox c, List<Item> items, string blank)
        {
            c.Items.Clear();
            c.Items.Add(new Item { Value = DBNull.Value, Name = blank });
            foreach (Item i in items) c.Items.Add(i);
        }

        private DataSheet Sheet { get { return this.DataFeed.GetDataSheet(SHEET); } }
        // the Build Stage Reuse sheet of this scenario; null in a library that has no such sheet (the box is then greyed out)
        private DataSheet Reuse { get { try { return this.DataFeed == null || this.DataFeed.Scenario == null ? null : this.DataFeed.Scenario.GetDataSheet(REUSE); } catch (Exception) { return null; } } }

        private object Value(string column)
        {
            DataSheet ds = Sheet;
            if (!ds.HasData()) return DBNull.Value;
            DataRow r = ds.GetDataRow();
            return r == null ? DBNull.Value : r[column];
        }

        private static void Select(ComboBox c, object value)
        {
            int idx = 0;
            for (int i = 1; i < c.Items.Count; i++)
                if (value != DBNull.Value && Convert.ToInt32(((Item)c.Items[i]).Value) == Convert.ToInt32(value)) { idx = i; break; }
            if (c.Items.Count > 0) c.SelectedIndex = idx;
        }

        private void WriteSource(ComboBox c, string column)
        {
            if (m_refreshing) return;
            Item i = c.SelectedItem as Item;
            Sheet.SetSingleRowData(column, i == null ? DBNull.Value : i.Value);
        }

        // ---- tertiary units ---------------------------------------------------------------------------------------------------
        private static IEnumerable<DataRow> Live(DataTable dt) { return dt.Rows.Cast<DataRow>().Where(x => x.RowState != DataRowState.Deleted); }
        private static string Str(object v) { return v == null || v == DBNull.Value ? "" : Convert.ToString(v).Trim(); }

        // the package tables, read once: the states of every unit, and the stacks of presets.csv (the Stratum Sources sheet has no Stack column)
        private static void LoadTables()
        {
            if (s_states != null) return;
            var st = new Dictionary<long, string>(); var sk = new Dictionary<string, KeyValuePair<List<string>, string>>(StringComparer.OrdinalIgnoreCase);
            try
            {
                List<string[]> rows = Defaults.ReadCsv(Defaults.PackageFile("defaults", "strata", "unit-states.csv"));
                for (int i = 1; i < rows.Count; i++) { long id; if (rows[i].Length >= 2 && long.TryParse(rows[i][0], out id)) st[id] = rows[i][1]; }
                rows = Defaults.ReadCsv(Defaults.PackageFile("defaults", "strata", "presets.csv"));
                int ip = Array.IndexOf(rows[0], "Preset"), ik = Array.IndexOf(rows[0], "Stack"), ir = Array.IndexOf(rows[0], "StackRest");
                for (int i = 1; i < rows.Count && ip >= 0 && ik >= 0; i++)
                {
                    string stack = rows[i].Length > ik ? rows[i][ik].Trim() : ""; if (stack.Length == 0) continue;
                    List<string> m = stack.Split(';').Select(x => x.Trim()).Where(x => x.Length > 0).ToList();
                    string rest = ir >= 0 && rows[i].Length > ir && rows[i][ir].Trim().Length > 0 ? rows[i][ir].Trim() : m[m.Count - 1];
                    sk[rows[i][ip].Trim()] = new KeyValuePair<List<string>, string>(m, rest);
                }
            }
            catch (Exception) { }
            s_states = st; s_stacks = sk;
        }

        // the tertiary slot's sources (Stratum Sources rows), the stack members first, and the unit cells no source covers take (or 0)
        private List<DataRow> SlotSources(out long fill, out string slotName)
        {
            fill = 0; slotName = "";
            List<DataRow> src = Live(this.DataFeed.Project.GetDataSheet(SOURCES).GetData()).ToList();
            object v = Value("TertiarySourceId");
            DataRow slot = v == DBNull.Value ? src.FirstOrDefault(x => Str(x["Name"]) == "Federal Lands") : src.FirstOrDefault(x => x["StratumSourceId"] != DBNull.Value && Convert.ToInt32(x["StratumSourceId"]) == Convert.ToInt32(v));
            if (slot == null) return new List<DataRow>();
            slotName = Str(slot["Name"]);
            KeyValuePair<List<string>, string> stack;
            List<string> names; string rest;
            if (s_stacks.TryGetValue(slotName, out stack)) { names = stack.Key.ToList(); if (!names.Contains(stack.Value)) names.Add(stack.Value); rest = stack.Value; }
            else { names = new List<string> { slotName }; rest = slotName; }
            List<DataRow> res = names.Select(n => src.FirstOrDefault(x => string.Equals(Str(x["Name"]), n, StringComparison.OrdinalIgnoreCase))).Where(x => x != null && x["Number"] != DBNull.Value).ToList();
            DataRow rr = res.FirstOrDefault(x => string.Equals(Str(x["Name"]), rest, StringComparison.OrdinalIgnoreCase));
            if (rr != null && string.Equals(Str(rr["Fill"]), "Default", StringComparison.OrdinalIgnoreCase) && rr["DefaultId"] != DBNull.Value)
                fill = (long)(Convert.ToInt64(rr["Number"]) * OFFSET) + Convert.ToInt64(rr["DefaultId"]);
            return res;
        }

        // the study area's states (2-digit FIPS), or null for every state: a boundary file, all of CONUS, or a unit the table has no states for.
        // The scenario's own Study Area, else that of the first scenario it depends on that has one (as the Study Area page and stage 1).
        private HashSet<string> StudyStates(Dictionary<int, long> ids, out string where)
        {
            where = "all of CONUS";
            Scenario sc = this.Scenario; if (sc == null) return null;
            var chain = new List<Scenario> { sc }; if (!sc.IsResult) chain.AddRange(sc.Dependencies);
            foreach (Scenario d in chain)
            {
                DataSheet b = d.GetDataSheet("lucasCore_StudyAreaBoundary");
                if (b != null && b.HasData() && b.GetDataRow() != null && Str(b.GetDataRow()["BoundaryFileName"]).Length > 0) { where = "a boundary file, so every state"; return null; }
                DataSheet x = d.GetDataSheet("lucasCore_StudyArea"); if (x == null || !x.HasData()) continue;
                List<int> keys = Live(x.GetData()).Where(q => q["UnitId"] != DBNull.Value).Select(q => Convert.ToInt32(q["UnitId"])).ToList();
                if (keys.Count == 0) continue;
                var res = new HashSet<string>();
                foreach (int k in keys)
                {
                    long id; string s;
                    if (!ids.TryGetValue(k, out id) || !s_states.TryGetValue(id, out s) || s == "*") { where = "a study area unit with no states listed, so every state"; return null; }
                    foreach (string f in s.Split(';')) res.Add(f);
                }
                where = "state" + (res.Count == 1 ? " " : "s ") + string.Join(", ", res.OrderBy(q => q)) + (d == sc ? "" : " (the study area of \"" + d.Name + "\")");
                return res;
            }
            return null;
        }

        private DataSheet TSheet { get { try { return this.DataFeed == null || this.DataFeed.Scenario == null ? null : this.DataFeed.Scenario.GetDataSheet(TUNITS); } catch (Exception) { return null; } } }
        private HashSet<int> SavedTicks() { DataSheet t = TSheet; return t == null ? new HashSet<int>() : new HashSet<int>(Live(t.GetData()).Where(x => x["UnitId"] != DBNull.Value).Select(x => Convert.ToInt32(x["UnitId"]))); }
        private HashSet<long> Listed() { return new HashSet<long>(Live(this.DataFeed.Project.GetDataSheet(TLIST).GetData()).Where(x => x["ID"] != DBNull.Value).Select(x => Convert.ToInt64(x["ID"]))); }

        // the list, made again when the slot or the study area changed; ticks follow the saved units (none saved: all ticked)
        private void RefreshTertiary()
        {
            LoadTables();
            DataSheet ts = TSheet; m_tlist.Enabled = m_tall.Enabled = m_tnone.Enabled = m_tupdate.Enabled = ts != null && !(this.Scenario != null && this.Scenario.IsResult);
            if (ts == null) { m_tlist.Items.Clear(); m_tstate.Text = "This library has no Tertiary Units sheet: the Build uses every unit of the tertiary source."; return; }
            var ids = new Dictionary<int, long>(); var units = new List<TUnit>();
            foreach (DataRow x in Live(this.DataFeed.Project.GetDataSheet(ULIST).GetData()))
            {
                if (x["ID"] == DBNull.Value) continue;
                int key = Convert.ToInt32(x["SecondaryStratumId"]); long id = Convert.ToInt64(x["ID"]); ids[key] = id;
                string n = Str(x["Name"]); int c = n.IndexOf(": ", StringComparison.Ordinal);
                units.Add(new TUnit { Key = key, Id = id, Name = n, Short = c >= 0 ? n.Substring(c + 2) : n });
            }
            long fill; string slotName; List<DataRow> src = SlotSources(out fill, out slotName);
            string where; HashSet<string> states = StudyStates(ids, out where);
            List<long> nums = src.Select(x => Convert.ToInt64(x["Number"])).ToList();
            // a stack member's own fill unit never has cells (a member gives only its polygons): not listed
            var memberFill = new HashSet<long>(src.Where(x => x["DefaultId"] != DBNull.Value).Select(x => (long)(Convert.ToInt64(x["Number"]) * OFFSET) + Convert.ToInt64(x["DefaultId"])).Where(q => q != fill));
            string sig = string.Join(",", nums) + "|" + fill + "|" + (states == null ? "*" : string.Join(";", states.OrderBy(q => q)));
            if (sig != m_tsig || !m_tdirty)
            {
                List<TUnit> list = units.Where(u => nums.Contains((long)Math.Floor(u.Id / OFFSET)) && !memberFill.Contains(u.Id)).Where(u => {
                    string s; if (u.Id == fill) return true; if (!s_states.TryGetValue(u.Id, out s)) return false;
                    return s == "*" || states == null || s.Split(';').Any(states.Contains); })
                    .OrderBy(u => nums.IndexOf((long)Math.Floor(u.Id / OFFSET))).ThenBy(u => u.Id == fill ? 1 : 0).ThenBy(u => u.Short, StringComparer.CurrentCultureIgnoreCase).ToList();
                foreach (TUnit u in list) { u.Fill = u.Id == fill; u.Several = nums.Count > 1; }
                HashSet<int> saved = SavedTicks();
                m_tlist.BeginUpdate(); m_tlist.Items.Clear();
                foreach (TUnit u in list) m_tlist.Items.Add(u, saved.Count == 0 || saved.Contains(u.Key) || u.Fill);
                m_tlist.EndUpdate();
                m_tunits = list; m_tsig = sig; m_tdirty = false;
            }
            m_tstate.Tag = string.Format("{0} unit{1} of {2} in {3}.", m_tunits.Count, m_tunits.Count == 1 ? "" : "s", slotName.Length > 0 ? slotName : "the tertiary source", where);
            TertiaryState();
        }

        // the line under the list: what is listed, and whether the ticks are saved and in the library's list
        private void TertiaryState()
        {
            List<TUnit> ticked = m_tlist.CheckedItems.Cast<TUnit>().ToList();
            HashSet<int> saved = SavedTicks(); HashSet<long> listed = Listed();
            int lack = ticked.Count(u => !listed.Contains(u.Id));
            bool same = saved.Count > 0 && saved.SetEquals(ticked.Select(u => u.Key));
            string head = Convert.ToString(m_tstate.Tag) + " " + ticked.Count + " ticked. ";
            if (same && lack == 0) { m_tstate.Text = head + "Saved: this Build uses the ticked units, and all are in the library's Tertiary Stratum list."; m_tstate.ForeColor = Color.ForestGreen; }
            else if (same) { m_tstate.Text = head + string.Format("Saved, but {0} of them {1} not in the library's Tertiary Stratum list: press Update.", lack, lack == 1 ? "is" : "are"); m_tstate.ForeColor = Color.DarkOrange; }
            else { m_tstate.Text = head + (saved.Count == 0 ? "Not saved yet: press Update before the Build runs." : "Changed: press Update to save."); m_tstate.ForeColor = Color.DarkOrange; }
            Fit.Apply(m_scroll);
        }

        private void TickAll(bool on)
        {
            m_refreshing = true;
            try { for (int i = 0; i < m_tlist.Items.Count; i++) m_tlist.SetItemChecked(i, on || ((TUnit)m_tlist.Items[i]).Fill); }
            finally { m_refreshing = false; }
            m_tdirty = true; TertiaryState();
        }

        // saves the ticks in the Build's Tertiary Units sheet and adds the ticked units the library's Tertiary Stratum list lacks, both
        // through Studio, so a run started from this session sees them. Units already in the list stay: results may hold them.
        private void UpdateTertiary()
        {
            DataSheet ts = TSheet; if (ts == null) return;
            List<TUnit> ticked = m_tlist.CheckedItems.Cast<TUnit>().ToList();
            if (ticked.Count == 0) { MessageBox.Show(this, "Tick at least one unit.", "Tertiary units", MessageBoxButtons.OK, MessageBoxIcon.Information); return; }
            var want = new HashSet<int>(ticked.Select(u => u.Key));
            DataTable dt = ts.GetData();
            List<DataRow> drop = Live(dt).Where(x => x["UnitId"] == DBNull.Value || !want.Contains(Convert.ToInt32(x["UnitId"]))).ToList();
            if (drop.Count > 0) ts.DeleteRows(drop);
            HashSet<int> have = SavedTicks();
            List<TUnit> add = ticked.Where(u => !have.Contains(u.Key)).ToList();
            if (add.Count > 0) { ts.BeginAddRows(); foreach (TUnit u in add) { DataRow row = dt.NewRow(); row["UnitId"] = u.Key; dt.Rows.Add(row); } ts.EndAddRows(); }
            DataSheet pl = this.DataFeed.Project.GetDataSheet(TLIST); DataTable pt = pl.GetData();
            HashSet<long> listed = Listed();
            List<TUnit> define = ticked.Where(u => !listed.Contains(u.Id)).ToList();
            if (define.Count > 0) { pl.BeginAddRows(); foreach (TUnit u in define) { DataRow row = pt.NewRow(); row["Name"] = u.Name; row["ID"] = (int)u.Id; pt.Rows.Add(row); } pl.EndAddRows(); }
            m_tdirty = false; TertiaryState();
        }

        // a new tertiary source: the ticks saved for the old one would leave the new one no units, so they go
        private void ClearTicksForNewSource()
        {
            DataSheet ts = TSheet; if (ts == null) return;
            List<DataRow> rows = Live(ts.GetData()).ToList(); if (rows.Count > 0) ts.DeleteRows(rows);
            m_tsig = null; m_tdirty = false; RefreshControls();
        }

        public override void RefreshControls()
        {
            base.RefreshControls();
            if (this.DataFeed == null) return;
            m_refreshing = true;
            try
            {
                Select(m_secondary, Value("SecondarySourceId"));
                Select(m_tertiary, Value("TertiarySourceId"));
                try { RefreshTertiary(); } catch (Exception ex) { m_tstate.Text = "The tertiary units could not be listed: " + ex.GetType().Name + ": " + ex.Message; m_tstate.ForeColor = Color.Firebrick; }
                object tiles = Value("SpatialTiles"); int nt = tiles == DBNull.Value ? 1 : Convert.ToInt32(tiles); bool on = nt == 0 || nt > 1;
                m_tiled.Checked = on; m_tiles.Enabled = m_tileLevel.Enabled = on; m_tiles.Text = tiles == DBNull.Value ? "" : nt == 0 ? "auto" : Convert.ToString(nt);
                object lvl = Value("SpatialTilesStrata"); if (m_tileLevel.Items.Count == 4) m_tileLevel.SelectedIndex = lvl == DBNull.Value ? 1 : Math.Max(0, Math.Min(3, Convert.ToInt32(lvl) - 1));
                bool grid = m_tileLevel.SelectedIndex == 3;
                m_tileState.Text = !on ? "Off: runs on this Build are one job (unless a projection sets its own tiles in Run Settings). Stage 1's log says how many tiles automatic would use."
                    : grid ? (nt == 0 ? "Automatic grid: stage 1 cuts the land into rectangles of equal land cells and logs the cells in a tile. The number is the square root of the land cells in thousands (17 tiles for 275,000 cells, 32 for a million), capped by the cores: past that, merging the tiles costs more than smaller tiles save. " : string.Format("{0} grid tiles: rectangles of equal land cells, written by stage 1. ", nt)) +
                             "A tile's size follows the number of cells, not km, so the same number suits a 30 m and a 150 m model. Grid tiles split strata units: they are for the historical run, and a projection with targets uses whole Secondary units or its own Run Settings."
                    : nt == 0 ? string.Format("Automatic: stage 1 packs whole {0} units into as many tiles as still shorten the run (the largest unit sets the limit, capped by the cores) and logs the choice, the speed-up and the memory each job needs. Type a number to choose it yourself.", m_tileLevel.SelectedItem)
                    : string.Format("{0} tiles of whole {1} units: written by stage 1, which logs whether more tiles could help (type auto for the automatic number).", nt, m_tileLevel.SelectedItem);
                DataSheet ru = Reuse; object rb = DBNull.Value;
                try { if (ru != null && ru.HasData()) { DataRow rr = ru.GetDataRow(); if (rr != null) rb = rr["Rebuild"]; } } catch (Exception) { ru = null; }
                m_rebuild.Checked = rb != DBNull.Value && Convert.ToInt32(rb) == 2; m_rebuild.Enabled = ru != null;
                m_root.Enabled = this.ShouldEnableView();
            }
            finally { m_refreshing = false; }
            Fit.Apply(m_scroll);
        }

        protected override void OnRowsAdded(object sender, DataSheetRowEventArgs e) { base.OnRowsAdded(sender, e); if (!m_refreshing) RefreshControls(); }
        protected override void OnRowsModified(object sender, DataSheetRowEventArgs e) { base.OnRowsModified(sender, e); if (!m_refreshing) RefreshControls(); }
        protected override void OnRowsDeleted(object sender, DataSheetRowEventArgs e) { base.OnRowsDeleted(sender, e); if (!m_refreshing) RefreshControls(); }
    }
}
