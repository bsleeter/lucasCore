// =============================================================================
// StsimRuns.cs - the ST-Sim runs of a project (historical runs and projections) for the pages that pick one: Run Figures, Compare Runs
// =============================================================================
// A run is a result scenario whose pipeline holds the ST-Sim stage. Results hang off the scenarios that made them (Scenario.Results);
// Project.Results is only the active results. Pages reread the list whenever a drop-down opens, so a run that finished while the page
// was open is listed. When the pipelines cannot be read every result is listed.
// =============================================================================
using System;
using System.Collections.Generic;
using System.Data;
using System.Linq;
using SyncroSim.Core;

namespace lucasCoreUI
{
    internal class RunItem
    {
        public object Key; public string Name;
        public override string ToString() { return Name; }
    }

    internal static class StsimRuns
    {
        private static IEnumerable<DataRow> Live(DataTable dt) { return dt.Rows.Cast<DataRow>().Where(r => r.RowState != DataRowState.Deleted); }

        // "[id] name" (a result's DisplayName already starts with its id)
        public static string Name(Scenario s) { return s.DisplayName.StartsWith("[" + s.Id + "]") ? s.DisplayName : string.Format("[{0}] {1}", s.Id, s.DisplayName); }

        // why the last List found no runs, for the pages to show; blank when it found some
        public static string Problem = "";

        // the result scenarios of the project, newest first: every scenario's own Results. Project.Results holds only the active results
        // (the toolbar's Results list), so a page that read it alone listed no runs until some were made active
        public static List<Scenario> Results(Project p)
        {
            return p.Scenarios.Cast<Scenario>().SelectMany(s => s.Results.Cast<Scenario>()).Concat(p.Results.Cast<Scenario>())
                .GroupBy(s => s.Id).Select(g => g.First()).OrderByDescending(s => s.Id).ToList();
        }

        // the runs of the project, newest first. A result whose pipeline cannot be read, or reads empty, is listed: Studio may not have
        // loaded the sheets of a result another process wrote while the library was open
        public static List<RunItem> List(Project p)
        {
            List<Scenario> res;
            try { res = Results(p); }
            catch (Exception e) { Problem = "the project's results could not be read: " + e.Message; return new List<RunItem>(); }
            HashSet<int> stsim = null;
            try
            {
                stsim = new HashSet<int>(Live(p.GetDataSheet("core_StageName").GetData())
                    .Where(r => Convert.ToString(r["Name"]).IndexOf("ST-Sim", StringComparison.OrdinalIgnoreCase) >= 0).Select(r => Convert.ToInt32(r["StageNameId"])));
            }
            catch (Exception) { }
            Func<Scenario, bool> isRun = s =>
            {
                if (stsim == null || stsim.Count == 0) return true;
                try
                {
                    List<DataRow> pipe = Live(s.GetDataSheet("core_Pipeline").GetData()).ToList();
                    return pipe.Count == 0 || pipe.Any(r => r["StageNameId"] != DBNull.Value && stsim.Contains(Convert.ToInt32(r["StageNameId"])));
                }
                catch (Exception) { return true; }
            };
            List<RunItem> runs = res.Where(isRun).Select(s => new RunItem { Key = s.Id, Name = Name(s) }).ToList();
            Problem = runs.Count > 0 ? "" : res.Count == 0 ? "no scenario in this project has a result yet."
                : string.Format("none of the project's {0} results has the ST-Sim stage in its pipeline.", res.Count);
            return runs;
        }

        // the drop-down line of a saved run that List left out: its name when it is a result of this project, else why not
        public static RunItem Missing(Project p, int rid)
        {
            Scenario s = null;
            try { s = Results(p).FirstOrDefault(x => x.Id == rid); } catch (Exception) { }
            return new RunItem { Key = rid, Name = s != null ? Name(s) : string.Format("[{0}] (not a result of this project)", rid) };
        }

        // the historical run a run starts from (its Projection Start), or -1. A projection's Projection Start is in the Projection Setup result
        // its scenario depends on, so the run's own sheet is read first, then its scenario's and that scenario's dependencies'
        public static int History(Project p, int rid)
        {
            try
            {
                Scenario s = Results(p).FirstOrDefault(x => x.Id == rid);
                if (s == null) return -1;
                var chain = new List<Scenario> { s };
                Scenario par = p.Scenarios.Cast<Scenario>().FirstOrDefault(x => x.Results.Cast<Scenario>().Any(r => r.Id == rid));
                if (par != null) { chain.Add(par); chain.AddRange(par.Dependencies.Cast<Scenario>()); }
                foreach (Scenario c in chain)
                {
                    DataSheet ds = c.GetDataSheet("lucasCore_ProjectionStart"); if (ds == null) continue;
                    DataRow r = Live(ds.GetData()).FirstOrDefault();
                    if (r != null && r["HistoricalScenarioId"] != DBNull.Value) return Convert.ToInt32(r["HistoricalScenarioId"]);
                }
            }
            catch (Exception) { }
            return HistoryInLibrary(p, rid);
        }

        // The same from the library file, as src/release.R reads it (rl_history): Studio does not always hold the dependencies of a scenario
        // that is not open, and then the lists above are empty. A run's answer does not change, so one found is kept
        private static readonly Dictionary<string, int> s_history = new Dictionary<string, int>();
        private static int HistoryInLibrary(Project p, int rid)
        {
            string key = LibrarySetup.Location(p.Library) + "|" + rid; int h;
            if (s_history.TryGetValue(key, out h)) return h;
            try
            {
                using (DataStore store = p.Library.CreateDataStore())
                {
                    object o = store.ExecuteScalar(string.Format("SELECT ps.HistoricalScenarioId FROM lucasCore_ProjectionStart ps WHERE ps.HistoricalScenarioId IS NOT NULL AND (ps.ScenarioId = {0} " +
                        "OR ps.ScenarioId IN (SELECT ScenarioId FROM core_ScenarioResult WHERE ResultId = {0}) " +
                        "OR ps.ScenarioId IN (SELECT d.DependencyId FROM core_ScenarioDependency d JOIN core_ScenarioResult r ON r.ScenarioId = d.ScenarioId WHERE r.ResultId = {0})) LIMIT 1", rid));
                    h = o == null || o == DBNull.Value ? -1 : Convert.ToInt32(o);
                }
            }
            catch (Exception) { return -1; }
            if (h >= 0) s_history[key] = h;
            return h;
        }
    }
}
