# lucasCore Quick Start

*Draft. Also as a [web page](quick-start.html). The [User Guide](user-guide.md) has the detail behind every step.*

Build a land-use and carbon model of one study area with the package's defaults, run its history from 1985 to 2023, project it forward under one climate future, and look at the maps and charts. Nine steps, each a few clicks in SyncroSim Studio.

![The nine steps: install the package, make the library, download the data; Build, historical run, Run Figures; Projection Setup, Projection Climate, projection](quickstart/path.svg)

*The whole path. Each box is one step below; the colour says what does the work.*

## Before you start

| You need | Detail |
| --- | --- |
| SyncroSim Studio | 3.2.1 or later, with the ST-Sim package 4.5.4 or later |
| R | 4.6, with the packages rsyncrosim, terra, sf, data.table, mgcv, jsonlite, curl, xml2, DBI and RSQLite |
| Disk space | About 65 GB for the national files every study area shares, and 1 to 2 GB for each study area |
| Two free logins | An email address for the LANDFIRE download service, and a NASA Earthdata token |
| The package file | `lucasCore-<version>.ssimpkg`, from the [Releases page](https://code.usgs.gov/LUCC/lucasCore/-/releases) |

**Start small.** Pick one county and keep the default 1 km cells. The first data download takes a few hours, most of it national files that are fetched only once. After that, expect the Build to take under an hour and each run minutes. A larger area or finer cells follow the same steps and take longer.

**The pictures** are from the User Guide's worked example, the Northern Sierra Nevada pyrome (P26) at 150 m, so names, numbers and versions in them differ from yours. Follow the text for what to enter.

**Three things come up in every step:**

- A double-click on the library, the Definitions project or a scenario opens its settings.
- Every scenario has a **Pipeline** (on its General tab): the list of stages it runs.
- A run writes a **result** under the scenario. Later steps depend on results, not on the scenarios that made them.

## Step 1. Install the package

1. In Studio, choose **File > Local Packages**.
2. Click **Install from File...** at the bottom and pick the `.ssimpkg` file.
3. Check that **lucasCore** and **stsim** are both in the list. If stsim is missing, add it with **Install from Server...**.

![The File menu with Local Packages marked](images/fig-1.1.png)

*File > Local Packages.*

![The Local Packages list with the lucasCore row outlined](images/fig-1.4.png)

*lucasCore in the list. Your version number will be newer.*

**More:** [User Guide 1.1](user-guide.md#11-install-the-package).

## Step 2. Make the library

1. Choose **File > New > Empty Library...**, and give it a name and a folder.
2. Double-click the library (the top line of the Explorer). On **General > Packages**, click **Add...**, tick **stsim** and click OK.
3. Click **Add...** again, tick **lucasCore** and click OK. lucasCore fills the library with its state classes, strata, carbon pools and lists. This takes a few seconds.
4. Double-click the **Definitions** project. On the **LUCAS Core (model builder)** tab, open **Data Sources** and set **Data Sources Home** to an empty folder on a drive with room. Leave every other path blank: a blank path reads the dataset from the home.

> **stsim first, then lucasCore.** Added the other way round, lucasCore is not added. Close the library and start again from a new one.

![The File menu with New and Empty Library marked](images/fig-1.5.png)

*A new, empty library.*

![The Add Package dialog with stsim ticked](images/fig-1.8.png)

*Add stsim first. Then add lucasCore the same way.*

![The library's Packages list with lucasCore and stsim](images/fig-1.10.png)

*Both packages in the library.*

![The Data Sources page with the Data Sources Home row marked 3 and every dataset path blank](images/fig-1.15.png)

*Data Sources Home (3). The green marks appear once the download of step 3 has filled the home.*

**Defaults cover:** every dataset path. Check once that the library runs R 4.6 ([User Guide 1.4](user-guide.md#14-library-settings)).

**More:** [User Guide 1.2 to 1.5](user-guide.md#12-create-an-empty-library).

## Step 3. Download the data

A Data Download scenario fetches every dataset the Build reads, cut to your study area, into the Data Sources Home.

1. Right-click **Definitions**, choose **New > Scenario** and name it `Data Download`.
2. On **General > Pipeline**, add one stage: **15 - Data Download**.
3. On the **LUCAS Core (model builder)** tab, open **Build > Study Area**. Pick the kind of unit (for example **Counties**), pick the unit, and click **Add**.
4. Open **Data Download**. At the bottom, type your **LANDFIRE email** and paste your **Earthdata token**. Leave the rest.
5. Tick **Check only** and run the scenario (right-click it, **Run**). It lists what would be fetched and how big it is.
6. Untick **Check only** and run again. When it ends, open the result's **Download Results**: every row should read done or skipped.

![The Pipeline page with one row, 15 - Data Download](images/fig-1.16.png)

*The pipeline: stage 15 alone.*

![The Study Area page with the kind of unit, the unit box and Add marked](images/fig-3.3.png)

*The study area: a kind of unit (3), a unit (4), Add (5). The example picks a pyrome; a county works the same way.*

![The How group of the Data Download page with Check only, the LANDFIRE email and the Earthdata token](images/fig-1.20.png)

*Check only (8) for the first run, and the two logins (12, 13).*

![Download Results: one row per dataset with its status and where it is](images/fig-1.21.png)

*Download Results. This is a rerun, so every dataset is already there and reads skipped.*

**Defaults cover:** every dataset ticked, a 10 km buffer, years 1985 to the latest, PRISM climate on its 800 m grid, and one climate model for the projections.

**More:** if a dataset fails, run the scenario again (finished files are kept); [User Guide 1.6](user-guide.md#16-downloading-the-data).

## Step 4. Build

The Build turns the national data into everything a run needs for your study area: the grid, land cover and stand age maps, growth curves, carbon flows, the historical record of change, and the starting carbon maps.

1. Make a scenario named `Build` (or rename the empty **New Scenario** Studio made with the library).
2. On **General > Pipeline**, add nine stages in this order: **0 - Stock-Flow Definitions**, **1 - Study Area and Strata**, **5 - Initial Conditions**, **2 - Fit Growth Curves**, **3 - Carbon Flows**, **4 - Spin-up and Initial Stocks**, **6 - Historical Transitions**, **7 - Climate Multipliers**, **8 - Initial Stock Maps**.
3. Give the Build its study area, one of two ways:
   - On **LUCAS Core (model builder) > Build > Study Area**, add the same unit as in step 3.
   - Or drag the **Data Download** scenario (or its result) onto the Build as a dependency and leave the Build's Study Area page empty. The page then lists the download's units and names where they come from, so the study area is entered once. Do this before step 2: the Build then inherits the download's pipeline, so untick **Inherit values** and choose **No Data** first, as in step 5.
4. Save (**File > Save**), right-click the scenario and choose **Run**. The Run Monitor shows the progress.
5. When it reads **Done**, open the result under the Build's **Results** folder and look at **Validation**: every check should read Pass.

![The Pipeline page listing the nine Build stages in run order 0, 1, 5, 2, 3, 4, 6, 7, 8](images/fig-3.2.png)

*The Build pipeline. Stage 5 comes before stage 2.*

![The Build Options page of the P26 example](images/fig-3.4.png)

*Build Options, for reference: nothing here needs changing. The example changed several settings; a new Build shows the defaults.*

![The Explorer with the Build scenario right-clicked and Run marked](images/fig-4.1.png)

*Run from the scenario's menu.*

![The Run Monitor with the Build running, its Result Id and status](images/fig-4.3.png)

*The Run Monitor. The Result Id (2) is the number of the result the next steps depend on.*

![The Validation page of a Build result with every row Pass](images/fig-4.7.png)

*Validation: one row per check.*

**Defaults cover:** 1 km cells; 1985 to 2023; States and Federal Lands as the reporting strata; forest type and stand age from TreeMap; the climate effects on growth and decay; every carbon assumption.

**More:** [User Guide 3](user-guide.md#3-the-build-scenario) for each setting, [4.4](user-guide.md#44-checking-the-result) for checking the result.

## Step 5. The historical run

ST-Sim simulates the study area from 1985 to 2023 with what the Build prepared.

1. Make a scenario named `Historical`.
2. Drag the **Build result** from the Build's Results folder onto it. It shows under the scenario's **Dependencies**.
3. On **General > Pipeline**, the Build's stages show in grey. Untick **Inherit values** at the bottom, choose **No Data**, then add one stage: **ST-Sim**.
4. On the **ST-Sim** tab, open **Run Control**: start year `1985`, end year `2023`, total iterations `1`, and tick **Run model spatially**.
5. Save and run.

![The Explorer with the Historical scenario and its dependency on the Build result](images/fig-5.2.png)

*The Build result as the dependency (3).*

![The Pipeline page showing the inherited Build stages in grey and the ticked Inherit values box](images/fig-4.14.png)

*A new scenario inherits its dependency's pipeline. Untick Inherit values (6).*

![The Data Options dialog with No Data marked](images/fig-4.15.png)

*Choose No Data, then add the stage you want.*

![The Pipeline page with one row, ST-Sim](images/fig-5.3.png)

*The run's pipeline: ST-Sim alone.*

![Run Control with start year 1985, end year 2023, one iteration and Run model spatially ticked](images/fig-5.4.png)

*Run Control.*

**Defaults cover:** the yearly tables, the maps and the carbon outputs, which come from the Build result.

**More:** [User Guide 5.2](user-guide.md#52-run-control-and-outputs); [5.3](user-guide.md#53-spatial-multiprocessing-optional) to split a large run into tiles.

## Step 6. First results: Run Figures

Run Figures draws report-ready maps and charts of a run.

1. Make a scenario named `Run Figures` and drag the **Build result** onto it (the Build result, not the run).
2. On **General > Pipeline**, untick **Inherit values**, choose **No Data**, and add **13 - Run Figures**.
3. Run it. **Run to draw** on its **Run Figures** page is left at **(the newest run)**.
4. Open the result: the figures are under **LUCAS Core > Figures and Analysis > Figures > Run Figures (PNG)**.
5. To copy them to a folder, select the result, open the **Export** tab below the Explorer, select **Run Figures (PNG)** and click **Open**.

![The Run Figures scenario's Pipeline page with the single stage 13 - Run Figures](images/fig-5.13.png)

*The pipeline: stage 13 alone.*

![The Run Figures page with the Run to draw drop-down](images/fig-5.14.png)

*Run to draw (34). Left alone, it draws the newest run.*

![Maps of state class in 1985 and 2023 and of the change between them](images/fig-5.16.png)

*Land cover change over the run.*

![Maps of total ecosystem carbon in 1985 and 2023 and of the change](images/fig-5.17.png)

*Total ecosystem carbon: first year, last year and the change.*

![The Export tab with Run Figures (PNG) selected and Open marked](images/fig-5.15.png)

*Exporting the figures to a folder.*

**More:** [User Guide 5.6](user-guide.md#56-run-figures-stage-13) lists every figure; [5.5](user-guide.md#55-checking-the-run) says what to check in a run.

## Step 7. Projection Setup

The Projection Setup prepares the future once: how much change each year gets (drawn from the historical record), where it goes, and the starting maps, taken from the end of the historical run.

1. Make a scenario named `Projection Setup` and drag the **Build result** onto it.
2. On **General > Pipeline**, untick **Inherit values**, choose **No Data**, and add **9 - Projection Transitions**, then **10 - Transition Suitability**.
3. On **LUCAS Core (model builder) > Projection > Run Settings**:
   - **End year**: for a first try, `2050` (blank runs to 2100).
   - **How the projection starts**: choose **Stand-alone** and pick your historical run from the list.
   - **Iterations**: `1`, the same as the historical run.
4. Save and run.

![The Projection Setup scenario with the Build result as its dependency and stages 9 and 10 as its pipeline](images/fig-6.1.png)

*The dependency (2) and the pipeline (4).*

![Run Settings with the end year, the Stand-alone choice and the iterations marked](images/fig-6.2.png)

*Run Settings: end year (6), the historical run to start from (7), iterations (8).*

**Defaults cover:** the transitions, where they go, fire, and which historical years are drawn.

**More:** [User Guide 6](user-guide.md#6-the-projection-setup).

## Step 8. Projection Climate

One small scenario for each climate future. It writes the yearly climate effects on growth and decay from one climate model run.

1. Make a scenario named after the future, for example `Climate SSP2-4.5`.
2. Drag the **Build result** onto it, then the **Projection Setup result**. The setup result shows on top.
3. On **General > Pipeline**, untick **Inherit values**, choose **No Data**, and add **11 - Projection Climate**.
4. On **LUCAS Core (model builder) > Projection > Climate**, pick the **Scenario (SSP)** and the **Climate Model**. The lists hold the runs your download fetched.
5. Save and run. It takes a few minutes.

![The climate scenario's Pipeline page with the single stage 11 - Projection Climate](images/fig-7.13.png)

*The pipeline: stage 11 alone.*

![The Projection Climate page with the scenario, climate model, replicate and last year](images/fig-7.14.png)

*The climate future: a scenario and a climate model (17).*

**Defaults cover:** the replicate, the last year (2100) and CO2 fertilization (Central).

**More:** [User Guide 7.3](user-guide.md#73-adding-a-climate-future).

## Step 9. The projection

1. Make a scenario named, for example, `Projection SSP2-4.5`.
2. Drag three results onto it, in this order: the **Build result**, the **Projection Setup result**, the **Projection Climate result**. The climate result ends up on top.
3. On **General > Pipeline**, untick **Inherit values**, choose **No Data**, and add **ST-Sim**.
4. On **ST-Sim > Run Control**: start year `2023` (the last historical year), end year `2050` (the setup's end year), total iterations `1`, and tick **Run model spatially**.
5. Save and run.
6. Run your **Run Figures** scenario again. It draws the newest run, and joins the historical run in front of it, so each figure runs from 1985 to the end of the projection.

![The dependencies of each kind of scenario: the Build result at the bottom, the Projection Setup result above it, the Projection Climate result on top](quickstart/dependencies.svg)

*The order of dependencies is the same in every model: Build, then Projection Setup, then Projection Climate on top.*

![Run Control with start year 2023, end year 2050, one iteration and Run model spatially ticked](images/fig-7.4.png)

*Run Control of the projection.*

![Carbon by pool from 1985 to 2050 and the yearly net carbon balance](images/fig-7.10.png)

*Carbon stocks from 1985 to 2050: the historical run and the projection in one figure.*

**More:** [User Guide 7](user-guide.md#7-projections).

## What each scenario needs

| Scenario | Depends on (top first) | Pipeline | You set |
| --- | --- | --- | --- |
| Data Download | nothing | 15 | Study Area, LANDFIRE email, Earthdata token |
| Build | nothing, or the Data Download for its study area | 0, 1, 5, 2, 3, 4, 6, 7, 8 | Study Area, unless it comes from the Data Download |
| Historical | Build result | ST-Sim | Run Control |
| Run Figures | Build result | 13 | nothing |
| Projection Setup | Build result | 9, 10 | the historical run, end year, iterations |
| Projection Climate | Projection Setup result, Build result | 11 | scenario (SSP), climate model |
| Projection | Projection Climate result, Projection Setup result, Build result | ST-Sim | Run Control |

## Where next

| To | See |
| --- | --- |
| Compare projections side by side | [User Guide 7.4](user-guide.md#74-comparing-runs-stage-14) |
| Follow harvested wood into products and landfills, and add it to the Run Figures | [User Guide 7.5](user-guide.md#75-harvested-wood-products-stage-18) |
| Draw maps and charts of the Build itself | [User Guide 4.5](user-guide.md#45-build-figures-maps-and-charts-of-the-build) |
| Make your own charts and maps in Studio | [User Guide 8.2](user-guide.md#82-charts-and-maps) |
| Use finer cells, other strata or another forest type map | [User Guide 3.3](user-guide.md#33-build-options) |
| Run many iterations, or split a large run into tiles | [User Guide 5.3](user-guide.md#53-spatial-multiprocessing-optional) and [6.2](user-guide.md#62-run-settings) |
| Understand how the scenarios fit together | [User Guide 2](user-guide.md#2-how-a-model-is-built-and-run) |

![The figure viewer showing a Compare Runs figure of total ecosystem carbon in three projections](images/fig-8.1.png)

*Compare Runs: three projections of the User Guide's example on one chart.*
