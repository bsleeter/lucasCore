# lucasCore User Guide

*A snapshot of the lucasCore User Guide, exported 2026-12-14. Also as a [web page](index.html), beside the [package](../blueprint/index.html) and [data](../blueprint/data.html) blueprints.*

How to build and run a LUCAS land-use and carbon model with the lucasCore SyncroSim package, walked through on the Northern Sierra Nevada pyrome (P26) at 300 m.

## About this guide

This guide builds and runs a LUCAS land-use and carbon model with the lucasCore package for SyncroSim, from an empty library to carbon projections. The worked example is the Northern Sierra Nevada pyrome (P26) at 300 m, built from 1985 to 2023 and projected to 2100.

It is for modelers who know SyncroSim's basics (libraries, projects, scenarios, results) and ST-Sim's state-and-transition ideas, but not this package. The science behind each stage is in the lucasCore plan and the stage scripts; this guide covers what to click, what to enter and what to check.

For a first model with every default, the [Quick Start](https://bsleeter.github.io/lucasCore/guide/quick-start.html) covers the same path in nine picture-led steps and links back here for everything else.

**Conventions**

- **Screen captures.** Each step that changes a setting shows the Studio window with the field outlined. Captures are taken from SyncroSim Studio 3.1 on Windows, most of them with lucasCore 1.x; where a page has changed since, the text describes the page as it is now.
- **Opening settings.** Library, project and scenario settings each open with a **double-click** on that item in the Explorer tree: the library (top line), the **Definitions** project under it, or a scenario under the project. The settings open as a tab on the right, with their own tabs across the top (General, LUCAS Core (model builder), ST-Sim, System) and a tree of pages on the left. Paths in this guide read tab > tree item, for example LUCAS Core (model builder) > LUCAS Core > Data Sources.
- **Scenario descriptions.** Every scenario gets a written description (double-click the scenario, General tab, Description) recording its purpose, dependencies, key settings and assumptions. Each chapter shows the P26 version.
- **Names.** Scenarios are named `<area> - <step>`, for example `P26 Northern Sierra Nevada - Build`, `P26 Northern Sierra Nevada - Historical 1985-2023`, `P26 Northern Sierra Nevada - Projection Setup`. SyncroSim names results after their parent with a run time stamp.
- **Result IDs.** Dependencies point at results, not at the scenarios that made them. Write down each result's ID as you go; later steps ask for them.
- **Preparation and runs.** lucasCore scenarios come in two kinds. Preparation scenarios run lucasCore stages and write the inputs a model needs (the Build, the Projection Setup). Runs are ST-Sim alone, with dependencies that supply every input (the historical run, each projection). Real runs are always stand-alone in this way.
- **Package version.** The text is current for lucasCore 2.6.0 on SyncroSim 3.2.1 with ST-Sim 4.5.4. lucasCore needs SyncroSim 3.2.1 or later.

**The workflow in one line.** Data Download (stage 15, once per region) → Build (stages 0-8) → Historical run (ST-Sim) → Projection Setup (stages 9-10, with the hand-over from the historical run) → Projections (ST-Sim, as many as needed).

### Where the pages are

A scenario's pages under **LUCAS Core** are in groups, each named for the kind of scenario that uses it and holding its settings first and its results after.

| Group | Settings pages | Inside it |
| --- | --- | --- |
| Data Download | Data Download | Download Results |
| Build | Study Area, Build Options, Ensemble, Stand Age, Forest Cover, Climate Options, Growth Curve Options, Minimum Harvest Age, Natural Change, Mortality | Carbon Assumptions, Crosswalks, Fitted Curves, Build Results |
| Projection | Run Settings, Land Use Change, Spatial Allocation, Fire, Mortality, Fuel Treatments, Forest Management, Post-Disturbance Recovery, Climate, Mortality and Climate, Fire and Climate, Sea Level | Projection Results |
| Figures and Analysis | Run Figures, Compare Runs, Wood Products | Figures (Build, Run, Compare and Wood Products figures), Summary Tables |
| Data Release | Release Information, Data Release | Model Record, Data Release results, Release Contents |

**Data Sources Used** and **Validation**, which every stage writes, are at the end of the list. SyncroSim shows a page only when a stage in the scenario's pipeline reads or writes it, so a scenario lists the pages of its own stages: a Build scenario shows the Build group and not the Projection pages. A page that seems to be missing means its stage is not in the pipeline yet.

## 1. Getting started

A lucasCore model lives in a SyncroSim library (`.ssim` file) that uses two packages: ST-Sim, which runs the state-and-transition and carbon simulation, and lucasCore, which builds everything ST-Sim needs from national data. This chapter installs lucasCore and makes the library.

**Before you start**

- SyncroSim Studio 3.2.1 or later, installed in `C:\Program Files\SyncroSim`, with the ST-Sim package (4.5.4 or later).
- R 4.6 with the packages rsyncrosim (tested with 2.1.13), terra, sf, data.table, mgcv, jsonlite, curl, xml2, DBI and RSQLite. SyncroSim runs every lucasCore stage in R; lucasCore needs no conda environment.
- The national data on a local drive (section 1.5 lists each source).
- The lucasCore package file, lucasCore-\<version>.ssimpkg, (section 1.1).

### 1.1 Install the package

SyncroSim keeps one list of installed packages for the whole computer. lucasCore is installed once, from its package file `lucasCore-<version>.ssimpkg`, then used by every library made from the starter.

1. Open the **File** menu.
2. Choose **Local Packages**.

![The File menu in SyncroSim Studio, with the File menu marked 1 and Local Packages marked 2](images/fig-1.1.png)

*Figure 1.1. File > Local Packages.*

The **Local Packages** tab lists every package installed on this computer, with its version.

3. At the bottom of the tab, click **Install from File...**.

![The bottom of the Local Packages tab, with the Install from File button marked 3](images/fig-1.2.png)

*Figure 1.2. The Local Packages tab. Install from File... is at the bottom left.*

4. In the **Open** dialog, go to the folder holding the package file and select `lucasCore-<version>.ssimpkg`.
5. Click **Open**.

![The Open dialog, with lucasCore-2.6.0.ssimpkg marked 4 and the Open button marked 5](images/fig-1.3.png)

*Figure 1.3. Choose the lucasCore package file.*

6. Check that **lucasCore** now appears in the list with its version (outlined), and **stsim 4.5.4** or later. ST-Sim must be installed too: if it is missing, install it with **Install from Server...**.

![The Local Packages list with the lucasCore 2.6.0 row outlined, below the earlier versions](images/fig-1.4.png)

*Figure 1.4. lucasCore in the Local Packages list, here below the earlier versions on this machine.*

> Several versions of a package can sit side by side in this list (stsim 4.3.8, 4.5.3 and 4.5.4 above). Each library records the version it uses.

> **For package developers.** To run lucasCore straight from a source folder, so that edits to its scripts take effect without reinstalling, register the folder instead, with Studio closed: `"C:\Program Files\SyncroSim\SyncroSim.PackageManager.exe" --xinstall="<path to the folder>"`. Never edit the folder while a scenario is running. `tools\build_ssimpkg.ps1` makes the package file from the committed source.

### 1.2 Create an empty library

1. Open the **File** menu.
2. Choose **New**.
3. Choose **Empty Library...**.

![The File menu with New and Empty Library marked 1 to 3](images/fig-1.5.png)

*Figure 1.5. File > New > Empty Library.*

4. In the dialog that opens, give the library a name and a folder. For the example: a folder of your choice, name `LUCAS P26 Northern Sierra Nevada`.
5. Click **OK**. The library opens in the Explorer with one project, **Definitions**, holding one empty scenario, **\[1\] New Scenario**. Chapter 3 makes it the Build.

![The Explorer of the new library: LUCAS P26 Northern Sierra Nevada marked 5, its Definitions project, and \[1\] New Scenario outlined; the folder in the title bar is greyed out here](images/fig-1.6.png)

*Figure 1.6. The new library in the Explorer, with its Definitions project and one empty scenario.*

### 1.3 Add ST-Sim first, then lucasCore

An empty library has no packages. lucasCore is an add-on to ST-Sim and needs ST-Sim's datasheets to be in the library before it is added. The Add Package dialog takes one package at a time, so this is two separate adds, in this order:

> **Order matters: add stsim first, then lucasCore.**
>
> 1. Add **stsim**, and click OK.
> 2. Then add **lucasCore**, and click OK.
>
> Added before stsim, lucasCore warns about missing datasheets, is not added, and its project definitions are never written. If that happens, close the library and start again from a new empty library (section 1.2).

Open the library's settings: **double-click the library** (the top line) in the Explorer.

1. On the **General** tab, choose **Packages**. The list is empty.
2. Click **Add...**.

![The library properties, General tab, Packages page marked 1 with an empty list, and the Add button marked 2](images/fig-1.7.png)

*Figure 1.7. The library's Packages list, empty in a new library.*

3. In the **Add Package** dialog, tick **stsim**.
4. Click **OK**.

![The Add Package dialog with stsim 4.5.4 ticked, marked 3, and OK marked 4](images/fig-1.8.png)

*Figure 1.8. Add ST-Sim first.*

5. Click **Add...** again.
6. Tick **lucasCore**.
7. Click **OK**. lucasCore now fills the Definitions project, which takes a few seconds.

![The Add Package dialog with lucasCore 2.6.0 ticked, marked 6, and OK marked 7](images/fig-1.9.png)

*Figure 1.9. Then add lucasCore.*

8. Check that the list shows **lucasCore** and **stsim 4.5.4** (outlined).

![The library's Packages list with lucasCore 2.6.0 and stsim 4.5.4 outlined](images/fig-1.10.png)

*Figure 1.10. Both packages in the library.*

> **The warning icon.** A package installed from a folder shows a warning triangle: SyncroSim reports it was "built for an undetermined version of SyncroSim". It does not affect runs and can be ignored. A package installed from its `.ssimpkg` file (section 1.1) carries its SyncroSim version.

When lucasCore is added, it fills the **Definitions** project with everything a lucasCore model shares. To check:

1. Double-click the **Definitions** project in the Explorer to open its properties.
2. Choose the **ST-Sim** tab.
3. Choose **States > State Class**. The list holds the model's 89 state classes.

![The Definitions project properties, ST-Sim tab, State Class list; Definitions marked 1, the ST-Sim tab 2 and State Class 3](images/fig-1.11.png)

*Figure 1.11. The state classes lucasCore wrote into the new library.*

| What | Where to see it (Definitions project properties) | Rows |
| --- | --- | --- |
| Primary strata: the FIA ecodivisions | ST-Sim > Strata > Primary Stratum | 19 |
| Secondary strata: every unit of every Stratum Source. Tertiary strata: the units ticked on Build Options (section 3.3.5), empty in a new library | ST-Sim > Strata > Secondary Stratum, Tertiary Stratum | 10,235; none |
| State classes, from NLCD land cover and FIA forest type groups | ST-Sim > States > State Class | 89 |
| Transition types and groups: land use, harvest, fire, drought and insect mortality | ST-Sim > Transitions | 169 types, 23 groups |
| Stock and flow types: the 14 carbon pools and their flows | ST-Sim > Advanced | 24 stocks, 78 flows |
| Stratum Sources (states, counties, HUCs, ecoregions, pyromes, federal lands, GAP status, parks, refuges, military installations, national forests, wilderness, tribal lands, BLM conservation lands, metropolitan areas, land manager and land designation) | LUCAS Core (model builder) > LUCAS Core > Stratum Sources | 19 |
| LOCA2 climate scenarios, models and replicates | LUCAS Core (model builder) > LUCAS Core | 3, 10 and 6 |

lucasCore also fills two lists that the Carbon Assumptions pages (chapter 3) pick from: the CBM-CFS3 ecozones and species types, with the turnover and decay rates each one sets.

4. Click the **LUCAS Core (model builder)** tab.
5. Click **CBM Ecozones**: 15 ecozones (**CBM Species Types** holds 194 species types).

![The Definitions project properties, LUCAS Core (model builder) tab marked 4, CBM Ecozones marked 5, and the list of 15 ecozones with the rates each sets outlined](images/fig-1.12.png)

*Figure 1.12. The CBM-CFS3 ecozones lucasCore wrote into the new library.*

> There is no Stock-Flow Definitions scenario: the flow order, flow diagram and group memberships are scenario data, and stage 0 of the Build writes them into the Build result (chapter 3), where every run finds them.

### 1.4 Library settings

Open the library's properties (double-click the library in the Explorer).

1. Choose the **System** tab.
2. Choose **Multiprocessing > General**.
3. Leave **Enable multiprocessing** unticked for now. The Build stages read and write whole national grids and run one at a time; section 5.3 turns multiprocessing on for runs.

![The library settings, System tab marked 1, Multiprocessing General page marked 2, with Enable multiprocessing unticked, marked 3](images/fig-1.13.png)

*Figure 1.13. Multiprocessing stays off for the Build.*

4. Choose **Tools > R**.
5. Check that **Run directly** is selected and that **R executable** points at R 4.6, here `C:\Program Files\R\R-4.6.1\bin\Rscript.exe`. Use **Browse...** if it points elsewhere.

![The library settings, System tab, Tools R page marked 4, with Run directly selected and the R 4.6.1 Rscript path, marked 5](images/fig-1.14.png)

*Figure 1.14. Every lucasCore stage runs in this R.*

### 1.5 Data Sources

The stages read national data from disk, and there are two ways to give a library its data. The usual way is to name a Data Sources Home folder and let a Data Download scenario fill it (section 1.6). The other is to point each dataset's path at a copy you already have. Either way the setting is made once per library, in the project's Data Sources sheet, and the two can be mixed: a path that is set is used, and a blank path reads the home.

1. In the Definitions project's settings, choose the **LUCAS Core (model builder)** tab.
2. Choose **LUCAS Core > Data Sources**. The datasets are grouped by kind: study area and strata, land cover, forest inventory and age, disturbance and fire, climate, soils and terrain, infrastructure and ownership, land use demand. Hover a dataset's name for its full description, source and download link; a grey note under a name says when it is needed.
3. In **Data Sources Home**, type the folder the Data Download will fill, or click **Browse...** to pick it. Choose a drive with room: P26 needs about 67 GB, 65 GB of which are copies shared by every study area (section 1.6); 36 GB of that is PRISM on its 800 m grid, where the 4 km grid is 2 GB. **Make folders** creates the empty layout; the Data Download does this too.
4. Each dataset has a path box. A new library starts with every path blank, and a blank path reads the dataset from the home. To use a copy you already have, type or paste its path; a long path shows its end, and hovering it shows the whole path. You can also
5. click **Browse...** to pick the file or folder.
6. **Download** opens the page where the dataset can be downloaded by hand. Datasets in the USFS Research Data Archive open the archive and name their RDS identifier.
7. The mark at the end says where the dataset will be read from. **✓ home** means the home holds it; when the copy is in a region's folder the mark names it, for example **✓ home: regions/Pyrome-P26-Northern-Sierra-Nevada**. Hover the mark for the folder, the region it was downloaded for and its status. A set path shows a green tick, or a red cross for a path that does not exist on this machine. A blank path with nothing in the home reads **default**, **package copy** (the ecodivisions ship with lucasCore) or **user-supplied** (no public source).
8. A dataset whose home also holds a newer edition gets an edition drop-down at the end of its row. A library reads the edition it first read until you change it here (section 1.6.8).

![The Data Sources page with a home set: the LUCAS Core (model builder) tab marked 1, Data Sources 2, the Data Sources Home row marked 3, the blank Annual NLCD path box 4, its Browse 5 and Download 6 buttons, and its mark, home: 18 folders, marked 7; the other Land cover rows carry the same kind of mark, the Metadata parser path is greyed out here, and FIA Ecodivisions reads package copy](images/fig-1.15.png)

*Figure 1.15. Data Sources with a home set: every path is blank, and the marks show each dataset in the home, and in how many of its folders.*

The sources, and what each is used for:

| Source | Used for |
| --- | --- |
| FIA Ecodivisions | Primary strata and the model lattice (stage 1) |
| FIA Carbon Summary and FIA Disturbance Summary (USGS condition tables; not needed with FIA CONUS) | Growth curves and carbon calibration (stages 2-3) |
| FIA CONUS: the FIA DataMart tables of all states (PLOT, COND, TREE, COND\_DWM\_CALC, FIADB\_REFERENCE; about 15 GB) | Dead wood calibration, FIA measured dead wood method (stage 3); optional source for growth curves (stage 2) |
| Annual NLCD | Land cover and land-use change, 1985 onward (stages 5-6) |
| LANDFIRE EVT 2016, RCMAP vegetation state 1985, C-CAP, USFS forest type groups | Forest type and non-forest cover detail (stage 5) |
| NASA CMS Forest Age 1990 | Initial stand age when the Stand Age Source is NASA CMS (stage 5); TreeMap is the default |
| USFS LCMS annual change | Clearcut and partial harvest (stages 6 and 10) |
| MTBS burn severity, interagency fire perimeters | Historical fire and fire sizes (stages 6 and 9). MTBS classes 2, 3 and 4 are low, medium and high severity; class 1 (unburned to low) is left unburned |
| LANDFIRE disturbance, mean fire return interval | Spin-up return intervals and disturbance detail (stages 4-6) |
| FSim burn probability, FPA-FOD | Projected fire placement and ignitions, fire method 2 (stage 9) |
| PRISM, LOCA2 | Historical and projected climate multipliers (stages 7 and 11) |
| gNATSGO soil organic carbon | Soil carbon targets (stage 3) |
| Roads, elevation, SILVIS WUI, NCCPI, forest ownership | Suitability surfaces for projected land use and harvest (stage 10) |
| TreeMap 2016 | Forest type, stand age and site class of each forest pixel, from its FIA plot: the default forest type and stand age maps (stage 5); stocking by canopy (stage 8) |
| USFS Tree Canopy Cover | Forest in the start year and forest recovery after disturbance, with the default Forest Cover settings (stages 5 and 6); stocking (stage 8); where projected mortality falls (stage 9) |
| LANDFIRE Biophysical Settings | Forest potential for reforestation and the canopy rule (stages 5, 6 and 10); the carbon carrying capacity (stage 8) |
| USGS DSWE annual open water | Change among water, wetland and barren (stage 6) |
| RAP vegetation NPP, Cropland Data Layer, USGS tidal marsh NPP | Site productivity of grassland and shrubland, cropland and tidal marsh cells, when those Build Options are on (stage 8) |
| gNATSGO histosol share | The cells that start with peat (stage 8) |
| Strata polygons: states, counties, watersheds, ecoregions, pyromes, PAD-US, tribal lands (read through Stratum Sources) | The study area and the secondary and tertiary strata (stage 1); pyromes and GAP status for projected fire and exclusions (stage 9); the outline of the fitting region (stage 10) |
| Sweet et al. 2022 sea-level scenarios, NOAA marsh migration maps | Sea-level rise in projections, when it is turned on (stage 11) |
| RPA 2020 land use and forest products, EPA ICLUS, county population projections and estimates | Land-use and harvest demand in projections, for a demand method other than historical years (stage 9); the package ships the tables |

> The Data Download fetches NCCPI with the rest. With no home copy and a blank path, stage 10 fetches the crop productivity layer for its fitting region from Planetary Computer and caches it.

### 1.6 Downloading the data

A Data Download scenario fetches the datasets a Build needs into Data Sources Home, for one region: the study area's units plus a buffer. It runs stage 15 alone, before the Build, and needs no dependencies. One download serves every Build whose study area lies inside its region. A rerun fetches only what is missing, and partial files resume where they stopped.

#### 1.6.1 How the home folder is laid out

The home keeps each dataset at a fixed place under it, such as `land-cover/nlcd-annual` or `forest/fia-datamart`, which is where a blank path on the Data Sources page looks. It holds two kinds of copy:

- **Shared national copies, at the top of the home.** FIA DataMart, PRISM, LOCA2, FPA-FOD, TreeMap, the Cropland Data Layer, the tidal marsh NPP map, the USFS forest type tiles a region touches and the strata polygons (states, counties, watersheds, ecoregions, pyromes, PAD-US, tribal lands) are kept whole and shared by every study area: the growth curves fit on every state, the climate data cover CONUS, and the others are files that a second region would otherwise fetch again.
- **A region's clips, in `regions/<name>/`.** Every other dataset is cut to the region. Each region has its own folder, laid out like the home, so a second study area never touches the first one's files.

Each folder also has a `manifest.csv` (one row per dataset: its source, version and DOI, the region it covers, and whether it is done) and a `files.csv` (every file's size and SHA-256 checksum). The home's `settings.csv` holds the LANDFIRE email and the Earthdata token, and `logs/` holds a log of each download.

```
Data Sources/                      Data Sources Home
  manifest.csv  files.csv  settings.csv  logs/
  forest/fia-datamart/             FIA DataMart, all states (shared)
  climate/prism/  climate/loca2/   (shared)
  regions/
    Pyrome-P26-Northern-Sierra-Nevada/
      manifest.csv  files.csv
      land-cover/nlcd-annual/      41 years, 1985-2025
      land-cover/...  disturbance/...  soils-terrain/...  infrastructure/...
```

> **Write-once.** No file in the home is ever replaced. A rerun only adds files. A region that differs from one already downloaded needs its own name, and a new edition of a source goes beside the old one (section 1.6.8). A library's data therefore never change under it, and each Build records the files it read, with their checksums (section 4.4).

#### 1.6.2 Create the Data Download scenario

1. Right-click the Definitions project and choose **New > Scenario**. Its settings open on the **General** tab, **Summary** page.
2. In **Name**, type `P26 - Data Download`.
3. In **Description**, record the region, the datasets and the home. For the example:

```
Data Download for P26 Northern Sierra Nevada (Pyrome P26 + 10 km), By region, into Data Sources Home <your folder> (regions/Pyrome-P26-Northern-Sierra-Nevada). Every dataset the stage can fetch; years 1985 to the latest each source has; LOCA2 CanESM5 r1i1p1f1, SSP2-4.5 and SSP5-8.5. Pipeline: stage 15 alone. No dependencies. Run with Check only first.
```

4. Choose **Pipeline**, and add one stage: **15 - Data Download**.

![The Data Download scenario's Pipeline page with one row, 15 - Data Download, Run Order 1; Pipeline marked 4 and the stage list 5](images/fig-1.16.png)

*Figure 1.16. The Data Download pipeline: stage 15 alone.*

#### 1.6.3 Study Area

The region is the scenario's own **Study Area** page, at **LUCAS Core > Build > Study Area**: give it the Build's study area (section 3.2): named units, of one kind or several, or a boundary file of your own. SyncroSim shows a page only when a stage in the scenario's pipeline reads it. Stage 15 reads the Study Area, so the page shows here, in the Build group, not under Data Download. Stage 15 reads it itself, so the pipeline needs no stage 1. A Build that lists this scenario as a dependency takes its study area from here, so it is entered once (section 3.2.3). For the example, add **Pyromes: P26 Northern Sierra Nevada**.

> Counties and States are filled to their neighbours over 29 km when the Build makes its strata, so a Build of those units reaches 29 km past them. A Data Download for counties or states widens its buffer to at least 30 km to match, and the run log says so.

#### 1.6.4 The Data Download page

Choose **LUCAS Core > Data Download > Data Download**. The page has five groups.

**Region**

1. **Into Data Sources Home** shows the project's home folder (section 1.5). It is set on the Data Sources page, not here.
2. **Buffer around the study area (km)**: blank means 10.
3. **Home layout**: **By region** (the default) puts the region's clips in `regions/<name>` and the shared copies at the top. **National** ignores the Study Area and keeps every dataset whole at the top, for a home that will serve many study areas (section 1.6.7).
4. **Region name**: blank takes the name from the Study Area units, here `Pyrome-P26-Northern-Sierra-Nevada`. The line under it lists the regions the home already holds. Reusing a name adds to that region only when its Study Area matches.

![The Data Download page, Region group: Data Download marked 1, the home folder marked 2, the blank buffer box (blank = 10) 3, Home layout By region 4 and the blank Region name box 5, with the list of regions the home already holds under it](images/fig-1.17.png)

*Figure 1.17. Where the download goes.*

**Datasets**

5. Each dataset has a tick, grouped as on the Data Sources page. The text after its name says how it comes and its size in the P26 download. Hover a dataset for its national size, its source and any login it needs. **Tick all** and **Clear** set every tick; all ticked is the default. Datasets with no public source, and the ecodivisions that ship with lucasCore, are greyed. The line at the top totals the ticked datasets for a P26-sized region.

| The row says | What happens | Examples |
| --- | --- | --- |
| clipped by its source | The source's service cuts the region, so only the region is downloaded | Annual NLCD, LANDFIRE layers, fire perimeters, C-CAP, gNATSGO |
| the region read from a remote archive | The region is read out of a remote zip without downloading the zip | NFCMS forest types, LCMS, FSim, forest ownership |
| whole file fetched, then clipped | The whole file is downloaded once, clipped, and the whole copy deleted (unless Keep national copies is ticked) | RCMAP, NASA CMS stand age, MTBS |
| the states the region touches, fetched whole | The state files are downloaded and kept | SILVIS WUI |
| one national copy shared by every region | Downloaded whole into the top of the home, once | FIA DataMart, PRISM, FPA-FOD, LOCA2, TreeMap, the Cropland Data Layer, tidal marsh NPP |

![The Datasets group of the Data Download page: Tick all, Clear and the total line marked 6, then the Study area and strata, Land cover and Forest inventory and age rows, each with how it comes and its P26 size](images/fig-1.18.png)

*Figure 1.18. The datasets, each with how it comes and its P26 size.*

**Years**

6. **Years**: the annual datasets (NLCD, MTBS, LCMS, LANDFIRE disturbance, PRISM). Blank means 1985 to the latest each source has. The same group holds **PRISM grid**, the grid to fetch: **800 m** (default, about 36 GB for 1985 on) or **4 km** (about 2 GB). Fetch the grid the Build's Climate Options page names (section 3.4).

**LOCA2 climate projections**

7. Tick the climate models, scenarios and members to fetch. Historical always comes with them. **Project's models** ticks the models on the project's Climate Models list, and the total line gives the download. Models with no western-US monthly files (ACCESS-ESM1-5, CanESM5, MPI-ESM1-2-LR) come as CONUS files, so they are much larger: the two CanESM5 runs of the example are 15 GB. To use a model in a projection later, add it here, run the download again (only the new runs are fetched), then **Rescan LOCA2 folder** on the Projection Climate page (section 7.3).

![The LOCA2 group: scenarios ssp245 and ssp585 ticked, marked 7, CanESM5 ticked and outlined among the models, and the total line, 3 runs (9 files), outlined](images/fig-1.19.png)

*Figure 1.19. LOCA2 runs for the projections.*

**How**

8. **Check only**: lists what would download, and how big, without fetching anything.
9. **Keep national copies**: keeps the whole file of each "whole file fetched, then clipped" dataset at the top of the home, so a later region needs no second download. It has no effect on datasets clipped by their source.
10. **Fetch new editions**: see section 1.6.8. Leave it unticked.
11. **Downloads at once**: blank means 4.
12. **LANDFIRE email**: the LANDFIRE Product Service clips the LANDFIRE layers and needs an email address with each job.
13. **Earthdata token**: NASA CMS forest age needs an Earthdata login. Sign in at urs.earthdata.nasa.gov, choose **Generate Token** and paste the token here; tokens last 60 days. The email and the token are kept in the home's `settings.csv`, not in the scenario, so every download into that home uses them. The token is plain text there: set the `EARTHDATA_TOKEN` environment variable instead to keep it out of the folder.

![The How group: Check only ticked, marked 8; Keep national copies 9 and Fetch new editions 10 unticked; Downloads at once 4, marked 11; the LANDFIRE email 12, greyed out here; and the Earthdata token 13, shown as dots](images/fig-1.20.png)

*Figure 1.20. How the download runs, and the two logins.*

#### 1.6.5 Run it

1. With **Check only** ticked, run the scenario (section 4.1). It takes a few minutes and lists every dataset as "would download", with its size.
2. Untick **Check only** and run again.
3. Open the result's **Download Results**. There is one row per dataset: its status (done, skipped, would download, partial, manual, needs login, not needed or failed), files, size, minutes, and where it is or what to do next. A first download into an empty home shows each dataset done. Figure 1.21 is a run on a home that already held nearly all of P26: 37 rows are skipped, the two datasets the region lacked are done, and each row names the folder that holds it.

![The Data Download result's Download Results page, outlined in the tree, with the table of 39 datasets: 37 skipped and two done, USGS DSWE annual open water (41 files, 164 MB) and NOAA SLR Viewer marsh migration (21 files, 55 MB); the What to do next column is outlined, reading in regions/Pyrome-P26-Northern-Sierra-Nevada for the clips and at the top of the home for the shared copies such as FIA DataMart, LOCA2 and PRISM](images/fig-1.21.png)

*Figure 1.21. Download Results of a run on a home that already held most of P26: those datasets are skipped, the two it lacked are done, and each row says where it is.*

For P26 the first download took about 2.5 hours:

| Part | Time | Downloaded | Kept |
| --- | --- | --- | --- |
| FIA DataMart, all states (shared) | about 1 hour | 3.2 GB | 15.3 GB |
| LANDFIRE disturbance, 27 years (LFPS jobs) | about 40 minutes | 33 MB | 33 MB |
| Annual NLCD, 41 years (WCS tiles) | about 15 minutes | 276 MB | 276 MB |
| TreeMap 2016 | a few minutes | 5.4 GB | 5.4 GB (kept whole at the top of the home; 94 MB when it was clipped to the region) |
| LOCA2: ACCESS-CM2 SSP2-4.5; later CanESM5 SSP2-4.5 and SSP5-8.5 | 1 minute; 16 minutes | 0.4 GB; 15.3 GB | the same |
| Everything else | about 30 minutes | 3 GB | 1 GB |

In all, the P26 region's folder holds 1.5 GB and the shared copies about 65 GB. A rerun with nothing to fetch takes under a minute. A second study area downloads only its own clips; the shared copies are already there.

The download fetches PRISM on the 800 m grid unless the page's **PRISM grid** is set to 4 km: 602 files, about 36 GB, for annual temperature and precipitation and monthly precipitation from 1985 on. The same server delivered 140 GB in 67 minutes when this was tested. Both grids can sit side by side in the same `climate/prism` folder.

Then build. With the home set and the paths blank, every stage reads from the home. The Data Sources page marks each dataset **✓ home: regions/Pyrome-P26-Northern-Sierra-Nevada**, and the run log names the folder each dataset came from.

#### 1.6.6 When something goes wrong

- **A dataset failed.** Download Results gives the error. The servers are busy at times: rerun the scenario. Finished files are kept and partial ones resume. Annual NLCD checks every tile and fetches again any that come back blank.
- **Needs login.** The Earthdata token is missing or has expired. Make a new one (step 13) and rerun; the rest of the download is unaffected.
- **"by hand: ScienceBase no longer serves this file to a script".** ScienceBase now wants a person to download RCMAP vegetation state 1985. Open the [ScienceBase item](https://www.sciencebase.gov/catalog/item/6849f4f6d4be026f96d9dcca) in a browser, download `1985_vegetation_state.zip` (883 MB; it may ask you to tick a captcha or sign in), put it in a folder named `supplied` at the top of the home, and rerun. Only RCMAP is fetched. The zip can stay there for later study areas, and the manifest records that the copy was supplied by hand. Do not build without it in the western US: the Build still runs, but takes grassland and shrubland types from NLCD.
- **The CDL will not download, or the Data Sources page shows "✓ home failed".** The CDL zips are 1.6 to 2.0 GB each, and some networks stop them. Download the years 2014 to 2025 from [NASS](https://www.nass.usda.gov/Research_and_Science/Cropland/Release/) in a browser, unzip each one, and put the files, named `<year>_30m_cdls.tif`, in `land-cover/cdl` at the top of the home. Then rerun the Data Download. It takes any year whose file is the national 30 m layer as it is, records it with its checksum as by hand, and fetches only the years still missing. "✓ home failed" means the files are in place but the last download of the CDL failed. The rerun records the files and clears it.
- **A source will not serve a file to the download, or a national file is already on disk.** Any dataset whose home place is one file (FSim burn probability, forest ownership, the LANDFIRE layers, the strata files and others; the Data Sources page shows the place) can be put there by hand. Copy the source's national file into its place at the top of the home, for example `disturbance/fsim/CONUS_BP.tif` or `infrastructure/forest-ownership/forest_own1.tif`, then run the Data Download. It finds the file, checks that it reads as a raster or a vector layer and spans the conterminous United States, records it with its checksum as a national copy supplied by hand, and fetches nothing; the log says so. Builds then read it for any region. A file that does not span the country is not taken, the log says why, and the dataset is fetched as usual. The download cannot tell which edition a file placed by hand is, so it records the version this release expects: use the file the Data Sources page names.
- **"write-once: regions/... already holds ... for ..."** The region name is in use for a different region. Give this download its own Region name; nothing is fetched until you do.
- **The Build stops with "... was downloaded for ... and does not cover the study area".** The home holds that dataset for a smaller region. Run a Data Download for this study area, or for one that holds it.

#### 1.6.7 More study areas, and a national home

With **By region**, each new study area gets its own download and folder, and the shared copies are fetched only the first time. A Build reads each dataset from the smallest region whose box covers its study area, so one large download, such as all of California, serves every Build inside it: P26, P29 and Placer County.

**National** keeps every dataset whole at the top of the home, so any study area in CONUS reads from it with no further download. It is about 175 GB: Annual NLCD alone is 56 GB, at 1.4 GB a year, and the gNATSGO soil layers are about 9 GB each. MRLC served the NLCD files at about 1.3 MB/s when this was tested, so a national home is an overnight job; a stopped run resumes. The national files and a region's clips are the same cell for cell. From lucasCore 1.9 a national home also takes PRISM at 800 m for five variables (precipitation, mean, maximum and minimum temperature, and maximum vapour pressure deficit), annual and monthly: about 130 GB more for 1985 on. From lucasCore 2.0 it can also take USFS Tree Canopy Cover for all of CONUS, about 230 GB more.

#### 1.6.8 New editions

When a source publishes a new version, the next download says so in Download Results ("new edition ... available") and skips the dataset. Tick **Fetch new editions** to fetch it. The new edition goes into `editions/<version>/` inside the folder that holds the old one, and the old one is never changed.

A library keeps reading the edition it first read; a Build never switches by itself, and its run log says when a newer edition is in the home. To switch, choose the edition in the dataset's drop-down on the Data Sources page (section 1.5, step 8) and confirm. The library's results were built from the old edition, so rebuild before comparing new results with old.

### 1.7 Updating a library to a new version of lucasCore

A library records the version of each package it uses, and Studio opens it with that version for as long as that version is installed. Installing a newer lucasCore (section 1.1) therefore changes nothing in the libraries you have: each keeps its version, and that version's pages, until you change it. Earlier versions stay installed beside the new one.

Changing a library to a newer version changes its structure, and that cannot be undone. Before it starts, SyncroSim makes a backup by itself: a file ending `-PRE-UP.ssimbak` in the folder `<library>.ssim.backup`, beside the library. It does so while **Backup library before applying updates** is ticked on the library's **System > Backup** page, so check that it is ticked.

1. Let any run finish, and install the new package file as in section 1.1.
2. Open the library, double-click it in the Explorer, and on the **General** tab choose **Packages**. The list shows lucasCore with the version the library uses.
3. Select **lucasCore** and click **Change...**. Studio first looks at SyncroSim's online package server. Without a connection it says it cannot connect and shows only the versions installed on this computer, which is all you need: click **OK**.
4. In the **Change Package** dialog, tick the new version and click **OK**.
5. Studio warns that the change needs a restart and an irreversible library update. Click **OK**. Studio makes the backup and closes.
6. Start Studio and open the library again. The **Update Library** dialog lists the version the library will have. Click **Apply**.
7. On **Packages**, check that lucasCore shows the new version.

![The Update Library dialog: This Library must be updated before it can be used, a list with lucasCore and version 2.6.0, and the Apply and Cancel buttons](images/fig-1.22.png)

*Figure 1.22. The Update Library dialog, shown when the library is next opened. The library's folder is greyed out here.*

The update adds the new version's pages, columns and definitions. The scenarios and results already in the library are kept as they are, and a new page starts with its defaults. The package's CHANGELOG lists what each version changed.

**To go back**, restore the backup into a new folder and open the library there. The earlier lucasCore version must still be installed.

```
"C:\Program Files\SyncroSim\SyncroSim.Console.exe" --restore --lib="<library>.ssim.backup\<name>-PRE-UP.ssimbak" --folder="<new folder>"
```

> **Do not open a library with a newer package to try it out.** Copy the library first, with its `.ssim.data` folder, and update the copy.

## 2. How a model is built and run

A lucasCore model is a chain of scenarios. Two **preparation** scenarios run lucasCore stages and write inputs; **runs** are ST-Sim alone and take every input from their dependencies. A dependency supplies whole data feeds, so the order of a scenario's dependencies matters: where two dependencies hold the same feed, the one listed first wins.

*Diagram: Runs are ST-Sim alone; their dependencies supply every input (lucasCore scenario chain · 2 preparation scenarios, 2 kinds of run)*

The Build is made once per study area. The historical run is made once per Build. A Projection Setup is made once per historical run it starts from and per set of projection rules; any number of projections (climate scenarios, iterations, years) then run on it.

| Scenario | Pipeline | Dependencies, in order | Writes |
| --- | --- | --- | --- |
| Data Download (once per region) | stage 15 | none | The datasets, into Data Sources Home (section 1.6); Download Results in the library |
| Build | stages 0, 1, 5, 2, 3, 4, 6, 7, 8 | none | Stock-flow definitions, strata and initial conditions, growth curves, carbon flows, spin-up stocks, historical transitions, historical (PRISM) climate multipliers, initial stock maps |
| Ensemble member Builds (optional) | the Build's stages | none | Copies of the Build with one or more settings changed, one per member listed on the Build's Ensemble page, for uncertainty in the starting conditions (section 3.11) |
| Model Record | stage 16 | Build result | Optional check of the Build's FGDC metadata record, which stage 17 also writes (Appendix B) |
| Historical run | ST-Sim | Build result | Land cover, transitions and carbon, start to end year |
| Projection Setup | stages 9, 10 | Build result | Projection transitions and fire to the end year in Run Settings, suitability surfaces, and the historical run's final state as the projection's starting maps |
| Projection Climate (one per climate future) | stage 11 | Projection Setup result, Build result (add the Build first, then the setup) | Climate multipliers of the projection years from one LOCA2 scenario, climate model and replicate |
| Projection | ST-Sim | Projection Climate result, Projection Setup result, Build result (add the Build first, then the setup, then the climate result) | Land cover, transitions and carbon, historical end to projection end |
| Data Release | stage 17 | Build result | Optional, for USGS releases. A folder with the runs' tables and maps, metadata records, a review packet and a backup of the library (Appendix B) |

> Why runs stand alone: an ST-Sim-only scenario can be rerun, copied for another climate scenario and run side by side with others under multiprocessing (sections 5.3 and 7.3). A scenario that runs lucasCore stages and then ST-Sim in one pipeline cannot run beside other scenarios.

**Times for P26 at 150 m.** Measured on this guide's P26 library and rounded, to show the level of effort rather than a promise. The ST-Sim runs use spatial multiprocessing with the five county tiles set in Build Options (section 3.3); the time in parentheses is the same run on the whole landscape as one job. Times are for one iteration; finer cells, larger areas or more iterations take longer.

| Step | Time | Notes |
| --- | --- | --- |
| Data Download, first time | about 2.5 hours | Once per region. FIA DataMart is about an hour of it, once per home. A rerun with nothing to fetch takes under a minute. |
| Build | about 1 hour | Once per study area. |
| Build Figures | 1–2 minutes |  |
| Historical run, 1985–2023 | about 2.5 hours (whole landscape: about 8 hours) | About 6 minutes of the 2.5 hours merges the tiles. Once per Build. |
| Historical Run Figures | about 1 minute |  |
| Projection Setup | 15–35 minutes |  |
| Projection Climate, each | about 5 minutes | Once per climate future. |
| Projection, 2023–2050 | about 2 hours (whole landscape: 5–6 hours) | Three projections run side by side took the same 2 hours as one alone. |
| Run Figures or Compare Runs, each | 1–2 minutes |  |
| All of it: Build to three compared projections | about 6 hours (whole landscape: about 15 hours) | Projections run side by side. |

## 3. The Build scenario

The Build turns national data into everything an ST-Sim run needs for one study area: the model grid and strata, state class and age maps, growth curves, carbon flows and spin-up stocks, historical transitions, climate multipliers and the initial carbon stock maps. Its settings open with a **double-click on the scenario** in the Explorer, on the **LUCAS Core (model builder)** tab.

> This chapter goes through every page of the Build, the ones the example leaves at their defaults included, and says briefly what each option does. The methods behind the options, and the evidence for the defaults, will be in the science document that accompanies lucasCore; links to it will be added here when it is published.

### 3.1 Name, describe and set up the scenario

1. In the Explorer, right-click the **Definitions** project and choose **New > Scenario**, then **double-click the new scenario** (in this library it gets the number 5). Its settings open as a tab, on the **General** tab, **Summary** page.
2. In **Name**, type `P26 - Build`.
3. In **Description**, record what the scenario is for and its key settings. For the example:

```
Build for the Northern Sierra Nevada pyrome (P26) at 300 m, 1985-2023, historical only.
Strata: primary FIA ecodivisions; secondary Counties, tertiary Federal Lands. Forest types and stand age from TreeMap.
Climate: tree-ring forest growth, RAP fit non-forest growth, Q10 decomposition; 10 climate response draws.
Carbon: FIA measured dead wood, gNATSGO soil (Carbon Assumptions pages). Growth curves copied from the national growth library (stage 2), 10 FIA draws.
Dependencies: the P26 - Data Download result (study area). Pipeline: stages 0, 1, 5, 2, 3, 4, 6, 7, 8.
```

![The Build scenario settings, General tab, Summary page: the scenario \[5\] P26 - Build marked 1 in the Explorer, Name P26 - Build marked 2, and the five-line description marked 3](images/fig-3.1.png)

*Figure 3.1. The Build's name and description.*

4. Choose **Pipeline**.
5. Add the stages, one per row, by picking each from the **Stage** list: **0 - Stock-Flow Definitions**, **1 - Study Area and Strata**, **5 - Initial Conditions**, **2 - Fit Growth Curves**, **3 - Carbon Flows**, **4 - Spin-up and Initial Stocks**, **6 - Historical Transitions**, **7 - Climate Multipliers**, **8 - Initial Stock Maps**. Run Order numbers them 1 to 9.

![The Pipeline page of the P26 Build listing the nine Build stages in run order 0, 1, 5, 2, 3, 4, 6, 7, 8; Pipeline marked 4 and the stage list 5](images/fig-3.2.png)

*Figure 3.2. The Build pipeline.*

> Stage 5 runs before stage 2: stage 2 needs only the study area, while stages 3 and 4 need stage 5's maps. Keep stage 2 in the pipeline when growth curves are copied from another library (section 3.5): stage 2 is the stage that makes the copy. The Build needs no dependencies: its carbon assumptions are set on its own Carbon Assumptions pages (section 3.7).

> Stage 0 writes the fixed LUCAS stock-flow definitions (flow diagram, flow order, stock and flow group memberships, output options) into the Build result, so every run that depends on the Build gets them.

### 3.2 Study Area

The study area is one or more named units, of one kind or of several (section 3.2.1), or a boundary file of your own (section 3.2.2). The kinds of unit are states, counties, HUCs, EPA ecoregions, pyromes, ecodivisions, federal lands, GAP status, National Park Service units, FWS refuges, DoD installations, national forests, wilderness areas, tribal lands, BLM National Conservation Lands or metropolitan areas. All of CONUS is the default.

1. Choose the **LUCAS Core (model builder)** tab.
2. Choose **LUCAS Core > Build > Study Area**.
3. In **Define the study area by**, pick the kind of unit from the drop-down: **Pyromes**.
4. Type or pick the unit in the box below, here **P26 Northern Sierra Nevada**.
5. Click **Add**. The unit appears in the list (outlined), and the line at the bottom of the page reads "Study area: 1 unit". Add more units to build a larger area; **Remove** takes the selected one out. To add units of another kind, pick that kind in the drop-down: the units already chosen stay. Picking All of CONUS clears the list, after asking.

![The Study Area page: the LUCAS Core (model builder) tab marked 1, Study Area 2, the kind of unit (Pyromes) 3, the unit box 4 and Add 5, with P26 Northern Sierra Nevada in the list and the line Inherit values from the P26 - Data Download result outlined at the bottom](images/fig-3.3.png)

*Figure 3.3. P26 Northern Sierra Nevada as the study area. In the example the Build takes it from the Data Download (section 3.2.3; the line outlined at the bottom of the page), so the page's own controls are greyed.*

#### 3.2.1 Units of several kinds

A study area can mix kinds of unit. For Olympic National Park, the national forest around it and their wilderness areas:

1. Pick **National Parks** and add **Olympic National Park**.
2. Pick **National Forests** and add **Olympic National Forest**. The park stays in the list.
3. Pick **Wilderness** and add each wilderness area.

The line at the bottom of the page then reads "Study area: 8 units of 3 kinds, taken together". The study area is every cell inside any of the units; where units overlap, a cell is counted once.

**Units you did not name leave the study area.** Where the boundaries of two sources disagree by a cell or two, the secondary or tertiary strata pick up slivers of units you did not name. Stage 1 removes those cells from the study area, and the run log names each unit removed with its cells. The rule, for a strata source you named units of:

- A unit you named stays, whatever its size.
- A unit you did not name is removed. One that holds 1% of the land or more is kept and logged instead: it is the land of a named unit of another kind, such as a named wilderness inside a forest you did not name.
- The class for cells no unit covers (Not designated wilderness, Non Federal) stays, unless it holds under 0.1% of the land.

Strata of a kind you named no unit of, such as states or HUCs under a park, are left alone. For the Olympic park and forest at 150 m, stage 1 removed 57 of 275,745 cells: 54 with no manager polygon, 1 of another owner class and 2 of a wilderness that was not named.

#### 3.2.2 A boundary file of your own

A file of polygons can be the study area in place of named units.

1. On the **Study Area** page, under **Or a boundary file of your own**, click **Browse...** and choose the file: a shapefile, GeoPackage, GeoJSON, KML or zipped shapefile, in any projection. A shapefile needs its .prj file beside it.
2. In **Study area name**, type the name the logs and figures use. Left blank, it is the file's name.

Choosing a file removes any units already chosen, after asking, and the unit list is switched off while a file is named. **Clear** takes the file out.

What the Build does with it:

- All the polygons of the file, in every layer, are taken together as one outline. A cell is in the study area when its centre is inside.
- The primary strata stay the FIA ecodivisions, and the secondary and tertiary strata are the sources chosen in Build Options (section 3.3). Every unit inside the outline is kept, since no unit is named.
- The Data Download makes its region from the outline plus the buffer. Its folder is named from the study area name and a short code of the outline, so an edited boundary gets a region of its own. The **Region name** on the Data Download page (section 1.6.4) still overrides it.
- The file is read where it is and is not copied into the library: keep it with the library when you move or share it. A Build run again after the file changed runs every stage (section 4.6).
- The run stops with what is wrong when the file has no projection, has no polygons, or lies outside the lower 48 states.

#### 3.2.3 Taking the study area from the Data Download

The Build can take its study area from the Data Download scenario, so it is entered once.

1. On the Build's **General > Dependencies** page, add the Data Download scenario (the scenario itself, not one of its results).
2. Leave the Build's own **Study Area** page empty: All of CONUS, and no boundary file.

The Build's Study Area page then lists the units, or names the boundary file, and says which scenario they come from. Stage 1 logs "Study area: taken from the scenario this Build depends on". No download is run by this. A study area set on the Build's own page replaces the one from the Data Download.

#### 3.2.4 Coast and near-shore water

The study area holds every cell inside its units that Annual NLCD maps, water included. The FIA ecodivision polygons, which give each cell its primary stratum, follow a generalized coastline and leave out sounds, bays, barrier islands and some coastal marsh. Stage 1 gives each such cell the nearest ecodivision (within 50 km on the grid; beyond that, the nearest polygon), and logs how many cells it filled. Nothing needs to be set. NLCD maps the ocean only a few kilometres offshore, so open sea stays out.

For Alligator River, North Carolina (five counties at 150 m), this adds 5,928 km² to the 6,977 km² the ecodivisions held, nearly all of it Pamlico and Albemarle Sound water (5,696 km²), with 170 km² of wetland. A Great Lakes study area gains the lake water NLCD maps in the same way.

### 3.3 Build Options

1. Choose **Build Options**.
2. **Cell size (m)**: `300`. A finer grid takes longer in every stage and every run; at 150 m a pyrome runs about 12 minutes per simulated year.
3. **Historical period**: start year `1985`, end year `2023`. Land use, disturbance and climate come from these years' data. Projections start the year after the end year; their end year is set in the Projection Setup (chapter 6) and their climate in a Projection Climate scenario, so the Build itself knows nothing about projections.
4. **Strata**: the primary strata are always the FIA ecodivisions (the growth curves are fitted on them). Choose the **Secondary** and **Tertiary** sources; here Counties and Federal Lands. Two sources, Land Manager and Land Designation, are made of the others (section 3.3.4).
5. **Land cover**: choose the **Forest type map** (TreeMap, the default; LANDFIRE EVT, with its gaps filled from neighbouring cells or from USFS forest type groups; or USFS forest type groups) and where **Stand age** comes from (TreeMap, the default, or NASA CMS Forest Age 1990). TreeMap (USFS, 30 m) gives every forest pixel an FIA plot: its forest type group, and its stand age moved from the plot's inventory year to the start year. Here TreeMap for both.
6. **Resampling to the grid**: how each year's 30 m Annual NLCD becomes the model grid. **Modal** gives each cell its most common 30 m class; **Area-matched** (default) makes every class's area in each secondary stratum unit equal its 30 m area, year by year, changing cells only where the 30 m totals move and never removing developed land. The start-year state classes and the land-use transitions both come from these maps. Here Area-matched; section 3.3.1 compares the two.
7. **Growth**: **Site productivity** is TreeMap site class (the default) or None. With TreeMap site class, each forest cell's growth is scaled by how productive its land is, on top of the climate multipliers, and its starting live and dead carbon by the same multiplier. The multiplier comes from the FIA site class of the cell's TreeMap plots, set for each forest type and ecodivision from the plots' live carbon against the growth curve. **Build Results > Site Productivity** lists the multipliers, and Build Figures maps them. A library made before 30 October 2026 needs tools/sync-library.R first. Here TreeMap site class, with Grass and shrub productivity (below) set to RAP NPP. The group has three more settings, each None by default, that do the same for other land: Grass and shrub productivity (each cell's RAP NPP of 2014-2023 over its ecodivision and class mean), Tidal marsh productivity (the USGS tidal marsh NPP map of 2015) and Cropland productivity (each cell's Cropland Data Layer crops at their county's NASS growth, 2014-2025). Stage 8 writes their multipliers.
8. **Spatial multiprocessing**: tick **Split runs into tiles** and choose the strata level the tiles follow. The number box then shows auto: stage 1 picks as many tiles as still shorten the run, and logs its choice, the speed-up and an estimate of each job's memory. Type a number to choose it yourself. P26 uses automatic tiles of Grid: blocks of equal land cells. Stage 1 writes the tile map into the Build result, so the historical run and every projection on this Build are split the same way; a projection can set its own tiles in its Run Settings. Units are packed into tiles of about equal area, largest first, so no county is split between tiles. The list also offers Grid: tiles of equal land cells that ignore the strata, for the historical run (section 5.3.1). Tiled runs also need library multiprocessing on (section 1.4), with about as many jobs as tiles. A change takes effect the next time the Build runs.

![The Build Options page: Build Options marked 1, cell size 300 marked 2, years 1985 to 2023 marked 3, strata Counties and Federal Lands marked 4 with the nine tertiary units ticked below, forest type map TreeMap and stand age TreeMap marked 5, and resampling Area-matched marked 6](images/fig-3.4.png)

*Figure 3.4. Build Options for P26: the grid, the years, the strata and the land cover.*

![The lower part of the Build Options page: site productivity TreeMap site class marked 7, with grass and shrub productivity RAP NPP and tidal marsh and cropland productivity None below it, and spatial multiprocessing, Split runs into tiles ticked, auto, Grid: blocks of equal land cells, marked 8](images/fig-3.5.png)

*Figure 3.5. Build Options for P26, further down the page: growth and spatial multiprocessing.*

At the top of the page, **Running the Build again** holds **Rebuild every stage**. Leave it unticked: a Build that is run again then copies the stages that would give the same result and runs only the rest (section 4.6).

> **Choose the strata with spatial multiprocessing in mind.** Tiles are whole units of one strata level (step 8), and every projected target then uses that level, so pick a Secondary or Tertiary source that makes good tiles: counties, as here, or HUCs. The strata cannot be changed after the Build.

#### 3.3.1 Modal or Area-matched resampling

The two methods turn the same 30 m Annual NLCD into the model grid in different ways, and the difference grows with the cell size. **Area-matched keeps each county's land-cover areas and their change over time right; Modal keeps each cell's own majority class.** For carbon and land-use change at 150 m or coarser, Area-matched is the better choice.

**Modal** gives each cell the most common 30 m class inside it. Anything smaller than half a cell disappears: at 150 m a 30 m road fills only 5 of a cell's 25 pixels, so roads and scattered rural development are mapped as the forest or shrub around them, and each area's dominant class is over-counted. Cells near the 50% line also flip between classes from one year to the next, so developed land appears and disappears.

**Area-matched** works per secondary stratum unit (a county for P26). In the start year, the cells with the largest 30 m share of each class take that class until the unit's 30 m area is met. Each later year changes cells only where the unit's 30 m totals move, and developed land is only ever added.

| P26 at 150 m | Modal | Area-matched |
| --- | --- | --- |
| Developed land in 1985 (30 m NLCD: 876 km²) | 275 km² (31%) | 876 km² (100%) |
| Area in the wrong class, mean of 1985-2023 | 1,078 km² | 47 km² |
| Cells that flip back and forth between classes | 917 km² | 183 km² |
| Developed land over 1985-2023 | flickers; 230 km² of it lost | only added; growth 105% of the 30 m growth |
| Initial ecosystem carbon | reference | 8.0 Tg C (1.65%) lower, mostly forest that Modal over-counts |
| What is right | each cell's own majority class | each county's class areas and their change |
| Stage 5 time | reference | about 12 minutes for 39 years (P26 Build, section 4.3) |

**When to choose which.** Use Area-matched for any study where land-use change, its rates or its carbon matter, which is most LUCAS work at 150 m or coarser. Use Modal to reproduce runs made with it (the CONUS 1 km model, for example), or when the class of a particular cell matters more than totals. A smaller cell size narrows the gap for either.

**Two limits of Area-matched.** The cells it makes developed are partly developed at 30 m, so the developed area is right over a county but not cell by cell. And a county's change follows its net change: where one place gains forest while another loses it, the two cancel, so gross transitions within a county are understated. The finer splits within an NLCD class (forest type, grassland and shrubland type, wetland type) still come from each cell's most common type with either method.

#### 3.3.2 Stand age

**LUCAS Core > Build > Stand Age** sets three things about the starting stand ages that stage 5 maps from the Stand Age Source (NASA CMS 1990 or TreeMap 2016, both at 30 m, moved to the start year).

![The Stand Age page of the P26 Build, Stand Age outlined in the tree: a cell's stand age from the pixel at its centre, forest burned or clearcut before the age map's year set to Estimate it, the age percentile, and Match to FIA plots on](images/fig-3.6.png)

*Figure 3.6. The Stand Age page at its defaults, as P26 uses it.*

**A cell's stand age.** A model cell holds many 30 m pixels. By default the cell takes the age of **the pixel at its centre**, so the landscape keeps the young and old stands the age map has; a cell whose centre pixel has no age takes the mean of its pixels that do. **Mean of the cell's pixels** is smoother from cell to cell but pulls every cell toward the middle: in the Yellowstone test area at 300 m it leaves almost no cell over 200 years, where 6% of the age map's pixels are. Since carbon does not rise in a straight line with age, a landscape of cell means does not hold the carbon of the stands it came from.

**Forest burned or clearcut between the start year and the age map's year.** The age maps were made after the start year. A stand that burned or was clearcut between 1985 and the map's year shows in the map as what grew back, or as its unburned remnants, not as what stood there in 1985. With **Estimate it** (the default), a forest cell inside an interagency fire perimeter of those years (found by stage 5), or clearcut in them (found by stage 6 from its harvest maps: a cell counts once its chance of a clearcut reaches one half), takes its start-year age from the first of:

1. the **stand age raster** under Manual settings, where it has a value;
2. the age for its forest type in **Ages by forest type** under Manual settings (a row for its ecodivision before a row for all ecodivisions);
3. **NASA CMS 1990**, where that map saw the stand before its fire or cut (a TreeMap Build, for a first fire or cut after 1990);
4. the **percentile** (blank = the 75th) of the ages of forest of its type in its ecodivision that neither burned nor was cut. The upper part is used because the stands a fire or a harvest takes are on average older than the ones it leaves; 50 assumes they were alike.

A cut stand is then still raised to its minimum harvest age at its cut where the estimate falls short (section 3.6). Selection harvest leaves the stand's age alone, as it does in a run.

**Keep the age map's value** turns this off.

**The age map against the FIA plots.** The age maps can misread how old a landscape is. Olympic National Park starts with 40% of its forest under 80 years in TreeMap and in NASA CMS alike, where the park's 104 FIA plots have 18%, and 45% over 250 years against 23% and 21%; the park started at 74% of its carbon capacity. A plot cannot correct the map where it stands, because public plot coordinates are moved by up to a mile, but the plots inside a study area do say how much forest of each age there is. Stage 5 reads them (the newest visit of each plot, its stand age moved to the start year; a stand that started after the start year is left out), and **Build Figures > Forest stand age** draws them beside the age map and the Build, whatever is chosen here.

**Match the age map to the FIA plots** (on by default) uses them. Within each forest type the forest cells keep the age map's order from youngest to oldest and take the plots' ages at the same rank, so the map says where the old forest is and the plots how much of it there is. A forest type with fewer plots than **Fewest plots for a forest type's own match** (blank = 30) is matched, together with the other such types, to all the study area's plots; a study area with fewer plots than that in all is not matched, and the Build log says so. The matching comes before the rules for burned and clearcut forest above, which then take their percentiles from the matched ages, and the manual settings still come first. On Olympic it moves the median forest age from 152 to 233 years. It needs the FIA DataMart Folder in Data Sources. **Build Results > Stand Age by Age Class** holds the shares the figure draws, and **Stand Age Matched to FIA Plots** the plots, cells and median ages of each forest type matched. Field stand ages of old forest are rough, and plots that could not be reached are missing, so the plots are a second estimate, not the truth.

**Manual settings.** Both are optional and come before the estimates above. The **stand age raster** is a raster of stand age in years, with the year its ages are for (blank = the start year). Every forest cell it gives a value takes that age, burned or not, so it serves both a local age map for part of the study area and a full replacement of the age source.

**Ages by forest type** is a table on the same page: a forest type, optionally an ecodivision, and the stand age in the start year for forest of that type that burned after it. Use it where the fire history is known. In the Yellowstone test area, 49% of the forest cells are inside a fire perimeter of 1986 to 2016, most of them the fires of 1988, and the fire history literature describes the stands that burned as old; an age of 200 years or more for lodgepole pine is the kind of value this table is for.

**Build Results > Stand Age Summary** lists, for each forest type, how many cells each rule set, their mean age and the mean age the age map had given them; **Stand Age Summary: Cut Stands** does the same for the stands stage 6 set. The run log has the same, with the percentile age of each forest type.

> **The rules below still apply.** A cell the annual NLCD shows regrowing, starting in a disturbed class or reforesting later takes its age from those rules (section 3.3.6), after the stand age rules here.

#### 3.3.3 Forest cover

**LUCAS Core > Build > Forest Cover** sets what starts as forest. Every class comes from the annual NLCD of the start year; this page decides what else is forest.

![The Forest Cover page of the P26 Build, Forest Cover outlined in the tree: forest in the start year from Annual NLCD and tree canopy cover, the canopy rule Only where LANDFIRE BpS is forest with a blank threshold, cells that become forest Area-matched, recovery by NLCD forest or tree canopy cover at the threshold, and carbon of a forest cell By the cell's tree canopy cover](images/fig-3.7.png)

*Figure 3.7. The Forest Cover page of the P26 Build.*

**Annual NLCD**. A natural cell is forest when NLCD maps it as forest in the start year or in any later year; cells that NLCD shows becoming forest later are then given their own start (regrowing, disturbed, or reforesting later; section 3.3.6). Annual NLCD maps much open western forest as shrub or grass. In 2016 it has 44% of Yellowstone's land and 66% of the Northern Sierra Nevada pyrome's as forest or woody wetland, where the forest inventory (FIA) has 83% and 85%.

**Annual NLCD and tree canopy cover.** (the default). As above, and a cell NLCD maps as barren, shrub or grass in the start year also starts as forest when at least half of its 30 m pixels pass the canopy rule: tree canopy cover in the start year at or over the **threshold** (blank = 10%, FIA's own definition of forest land), on land whose LANDFIRE BpS is forest. The cell takes the forest type map's type and the age map's age; where it burned or was cut before the age map's year, the Stand Age rules apply (section 3.3.2). The canopy is the USFS Science Tree Canopy Cover (30 m, 1985 to 2023), so the start year must be one of those years.

| Region | FIA forest, share of land | NLCD forest and woody wetland | Canopy 10% on BpS forest | Canopy 10% anywhere |
| --- | --- | --- | --- | --- |
| Yellowstone | 83.3% (s.e. 1.9) | 44.0% | 85.8% | 90.9% |
| Northern Sierra Nevada (P26) | 85.3% (s.e. 1.0) | 65.8% | 85.8% | 90.1% |
| Great Dismal Swamp | 52.1% (s.e. 5.2) | 53.6% | 57.5% | 57.7% |

The table is for 2016, at 30 m, against the newest FIA plot visits of 2012 to 2022. **Anywhere** drops the BpS gate: the canopy product gives western shrubland and grassland a cover of 20 to 25%, so at 10% it takes in most of it; use about 15% with it. **Share that must count** (blank = 0.5) is how much of a cell must pass.

**Cells that become forest.** A cell is larger than a 30 m pixel and takes one class. With **A share of the cell's pixels** (the default), a cell becomes forest when that share of its pixels pass (blank = 0.5). On a coarse grid this adds forest where the land is mostly forest, as taking each cell's most common NLCD class does: at 500 m the Northern Sierra Nevada pyrome gets 93.7% forest where the same rule gives 87.2% at 30 m. With **Area-matched**, in each secondary stratum unit only as many cells become forest as bring the Build's forest area up to the area the rule gives at 30 m (NLCD forest and woody wetland, plus the barren, shrub and grass pixels that pass), taking the cells with the most canopy first, so the result does not depend on the cell size. Where the Build already has more forest than that (the any-year rule and the most-common-class rule can do this), no cell is added; Build Options: Land Cover Resampling = Area-matched removes that part.

What the option does not change at the start: forest that NLCD maps is never removed (a burned or cut stand with little canopy is still forest land), and developed land, farm land, water and wetlands keep their NLCD class.

**When a disturbed stand is forest again.** In the historical years (stage 6, section 3.6) a forest cell that burns at high severity or is clearcut waits in a disturbed class until the record shows it as forest. With **NLCD forest, or tree canopy cover at the threshold** (the default once the canopy rule is on), the cell returns to its forest type in the year NLCD maps it as forest for the second year running, or the year its share of pixels at the **recovery threshold** (blank = 40%; same BpS gate) has been at or over the cell share for two years running, whichever comes first. Both of those canopy years must come after any high-severity fire or clearcut on half or more of the cell, because the canopy map of the fire year still shows the stand that stood before it; LANDFIRE 2016 still counts as before. NLCD is slow to map an open regrowing stand as forest, and never does on a cell the canopy rule made forest, which would otherwise wait to the end of its window and convert to shrub or grass. The recovery threshold is higher than the start-year threshold on purpose. The canopy product does not fall under about 20% on forest that has just burned: on the pixels of Yellowstone's 1988 fires that MTBS maps as high severity, median canopy cover goes from 56% in 1987 to 20% in 1989, and 97% of them are still at or over 10%. At 30%, 8% of them count in 1989, 33% in 2000 and 53% in 2023. **NLCD forest only** leaves the return as it is without tree canopy cover. The run log gives, for the cells that burned at high severity over most of their area, the share each record shows back by the end year and the median years it took.

Canopy recovery reads the tree canopy cover of every year of the Build, not only the start year: run the Data Download with **USFS Tree Canopy Cover** ticked for all the Build's years (the product ends in 2023; later years return by NLCD alone).

**Data.** Tree canopy cover is a data source like the others. Tick **USFS Tree Canopy Cover** on the Data Download page and run it for the study area: it lands in `land-cover/tree-canopy` of Data Sources Home, one file a year. A folder of your own can be set on the Data Sources page (USFS Tree Canopy Cover Folder). The canopy rule needs the start year, recovery by canopy every year of the Build, and stocking the start year and 2016. The USFS server is slow on some days; a download that fails can be rerun and fetches only the years still missing.

**Build Results > Forest by Tree Canopy Cover** lists, by forest type, the cells the rule made forest, what NLCD maps them as, and how many NLCD maps as forest in a later year. Its map is the share of each cell's pixels that pass the rule.

**Carbon of a forest cell (stocking).** The growth curves give every cell of a forest type the same carbon at an age. They are FIA's average over all forest land, open stands included, so a region's total is about right, but an open stand starts with too much carbon and a dense one with too little. With **By the cell's tree canopy cover** (the default), stage 8 multiplies a forest cell's starting live and dead carbon and its growth by a stocking multiplier:

- For a forest cell at least as old as the **stand age from which canopy shows stocking** (blank = 30 years), the multiplier is the cell's mean tree canopy cover in the start year over the mean of such cells of its forest type and ecodivision. It is kept within 0.3 to 2.5, and its mean is 1 in each forest type and ecodivision, so the type's total carbon stays about where FIA puts it.
- **How carbon follows canopy.** Where the Build has TreeMap 2016 (Data Sources: TreeMapFolder) and the tree canopy cover of 2016, stage 8 fits a curve for each forest type of the study area: TreeMap's live carbon of a cell against the cell's mean canopy, as a ceiling times c^b / (c^b + k^b), where k is the canopy at half the ceiling and b the steepness. The curve flattens where dense stands stop gaining carbon with canopy. It is fitted on mature forest with no fire perimeter and no loss of canopy between the start year and 2016, so that it shows stocking and not what a fire leaves; a forest type with fewer than 200 such cells takes the curve of all forest. The multiplier is then the curve's value at the cell's start-year canopy over its mean. Without TreeMap or the 2016 canopy, carbon is taken in proportion to canopy, and the run log says so.
- A younger stand has a low canopy for its age, which its growth curve already holds, so it takes the multiplier of the mature forest near it (within 10 km, in its ecodivision). So does forest that starts in a disturbed class, and every other land cell, which matters if it becomes forest during a run.
- A cell keeps its multiplier through a fire or a cut: the stand is assumed to grow back to the density the site carried.
- It multiplies with the site productivity multiplier (Build Options: Site productivity), which is about how fast a site grows trees, not how fully trees occupy it. The two go into one flow multiplier (Site Productivity), their product kept within 0.3 to 2.5.
- The carbon carrying capacity of a forest cell is scaled by the same multiplier (with the site productivity multiplier, as its starting stock is), so an open stand is compared with what its site carries, not with its forest type's average. It assumes today's canopy is the density the site can hold.

It works with either forest definition and needs the tree canopy cover of the start year. **Build Results > Forest Stocking** lists, by forest type, the cells, those with a multiplier of their own, their mean canopy, the multiplier and the curve used; **Forest Stocking: Maps** has the multiplier and the mean canopy of each cell.

**Build Results > Forest Area Check (FIA)** is made by every Build, whichever choice is set. It puts the Build's forest share of the land in the start year (forest, forested wetland and disturbed forest) beside FIA's forest land share for the study area, with FIA's standard error and plot count, and says whether the two are within two standard errors. Use it to tune the threshold and the cell share: rerun stage 5 with another value and read the table again. Three cautions: FIA's plots are recent (the newest visit of each plot in the last 12 inventory years) while the Build's figure is for the start year; plot locations are approximate, which matters for a small study area; and the figure is a simple ratio over plots, not FIA's stratified estimate. With fewer than 20 plots no comparison is made.

#### 3.3.4 Land Manager and Land Designation

Two strata sources are stacks of the others: each cell takes the unit of the first source in the stack whose polygons cover it. They suit a study area of public lands of several kinds, where no single source tells a park from a forest or wilderness from the rest.

| Source | Meant for | The stack, first to last | Cells none covers |
| --- | --- | --- | --- |
| **Land Manager** | Secondary strata | National Parks, FWS Refuges, National Forests, DoD Installations, Tribal Lands, Federal Lands | The Federal Lands owner class, or Non Federal |
| **Land Designation** | Tertiary strata | Wilderness, BLM National Conservation Lands | Not designated wilderness |

With Land Manager as secondary and Land Designation as tertiary, a cell keeps both: a park cell inside a wilderness is that park and that wilderness. A whole park boundary therefore stays one secondary unit, and its wilderness and non-wilderness parts are told apart by the tertiary strata.

Stage 1 logs how many cells each source of a stack gave. For Olympic National Park and Olympic National Forest at 150 m, Land Manager gave the park 162,722 cells and the forest 112,966; Land Designation gave six wilderness areas and 104,623 cells not designated wilderness.

- **Tiles.** Land Manager gives few secondary units (two here, the park with 59% of the land), so tiles of secondary units shorten a run little. Choose the Primary level for the tiles, or leave tiling off.
- **Wood products.** Neither stack names a state, so the wood products stage (section 7.5) asks for the Region on its own page.

#### 3.3.5 Tertiary units

Under the strata choices, the **Tertiary units** list shows the units of the tertiary source in the study area's states: the refuges of North Carolina for a study area in Dare County with FWS Refuges as tertiary, or every unit of every source of a stack (Land Manager lists parks, refuges, forests and the rest together). A study area drawn from a boundary file, or one unit the list has no states for, lists the units of every state.

1. Untick the units you do not want. All start ticked; Tick all and Untick all set every unit at once. A unit you untick is left out of the tertiary map, and its cells take the next source of a stack that covers them, else the source's fill unit (for FWS Refuges, Not National Wildlife Refuge System land). The fill unit is always ticked.
2. Press **Update**. This saves the ticks with the Build and adds the ticked units to the project's Tertiary Stratum list (ST-Sim > Strata) through Studio. The line under the list turns green when the ticks are saved and every ticked unit is in the list.
3. Run the Build.

Update must come before the Build: stage 1 stops, naming the units, if its tertiary map has a unit the project's list lacks. Update only adds to the list and never removes a unit, since earlier results may hold it. Changing the tertiary source clears the ticks.

> **Why the page, and not the Build, adds the units.** Studio keeps its own copy of the project's lists, and a run started from Studio uses that copy. The units added by Update are in Studio's copy at once.

#### 3.3.6 Natural Change: reforestation

**LUCAS Core > Build > Natural Change** holds the Build's rule for land that becomes forest during the record. Stage 5 starts a natural cell in its start-year class when the annual NLCD shows it becoming forest late in the record, or when its potential vegetation is not forest; a **Reforestation** transition then takes it to forest in the year NLCD does. Potential vegetation is LANDFIRE Biophysical Settings (BpS). Drought and insect mortality has a page of its own (section 3.9).

- **Transition**: on unless unticked. Off works in a projection alone; on needs a Build made with it on.
- **Cutoff (years)**: forest-potential land that first turns forest this many years after the start year counts as reforestation; sooner is regrowth, and the cell starts as young forest. Blank fits the cutoff by ecodivision.
- **Riparian, savanna**: whether land of those BpS groups follows the forest rule (the cutoff; the default) or the non-forest rule, under which any new forest is reforestation.
- **Draw from the last** (historical years; blank = 10): a projection draws its reforestation from these last years of the record, not the whole reference period. This one is read by the Projection Setup, not the Build.

The cutoff and the riparian choice need a new Build to take effect.

![The Natural Change page of the P26 Build, Natural Change outlined in the tree: Reforestation transition ticked, a blank cutoff, Riparian, savanna set to Forest potential, and a blank Draw from the last](images/fig-3.8.png)

*Figure 3.8. The Natural Change page at its defaults, as P26 uses it.*

### 3.4 Climate Options

1. Choose **Climate Options**.
2. Under **Climate effects**, set **Forest growth** to **Tree ring** (default), **Non-forest growth** to **RAP fit** (default) and **Decomposition** to **Q10** (default). Each gives year-to-year multipliers from PRISM relative to each cell's 1991-2020 normal; **None** turns an effect off. Both growth settings also offer **NCEAS NPP**: the year's productivity over the normal's, from the relations of productivity to yearly temperature and precipitation of Del Grosso and others (2008). It swings more from year to year than the fitted responses.
3. The same effects apply in projections. The climate that drives a projection (a LOCA2 scenario, climate model and replicate) is not chosen here: each climate future is its own small Projection Climate scenario on the Build's result (chapter 6), so one Build serves any number of them.

The P26 example leaves every effect at its default and sets **Climate response draws in the run** to 10 (described below the figure), the same number as **FIA draws in the run** on Growth Curve Options (section 3.5).

The page also has **Wetland growth**, for emergent marsh: **None**, **NCEAS NPP**, **Temperature** (default: growth follows the year's temperature only) or **Temperature and NCEAS NPP** (temperature for tidal marsh, which is not short of water, and NCEAS NPP for inland marsh). Wetland methane and wetland soil CO2 follow the year's temperature whenever Decomposition is Q10; their Q10 values are on Carbon Assumptions > Wetland Methane (section 3.7).

The page starts with **PRISM grid**: **800 m** (default) or **4 km**. It is the PRISM grid the Build reads, for the yearly climate multipliers here (stage 7) and for the ecodivision climate normals behind the growth curves and decay rates (stages 2 and 3). 800 m follows terrain more closely. The choice changes results little: in test Builds the growth curves moved by 0.02% on average and the multipliers by under 1% per cell and year. The PRISM folder must hold the grid chosen. If it does not, the Build stops at stage 2 and says what the folder holds: run a Data Download with PRISM ticked (section 1.6), or choose the other grid.

![The Climate Options page: Climate Options marked 1, the climate effects (PRISM grid 800 m, tree ring forest growth, RAP fit non-forest growth, temperature wetland growth, Q10 decomposition) 2 and the projection climate group with CO2 fertilization 3; between them the Decomposition Q10 boxes, blank, and Climate response draws in the run, 10](images/fig-3.9.png)

*Figure 3.9. Climate Options for P26: every effect at its default, and 10 climate response draws in the run.*

**Decomposition Q10** holds the base values of the temperature response of decay. A Q10 is how much faster a dead pool decays when it is 10 degrees C warmer: 2 doubles the rate and 1 is no response. The Build uses it twice. Carbon Flows sets each pool's decay rate at the ecodivision's mean temperature with it, and the decay calibration is fitted on top of that; Climate Multipliers and Projection Climate use it for the year-to-year response. There are three numbers, each from 1 to 5, and a blank keeps the value in Carbon Assumptions > Dead Organic Matter Parameters: **Litter and duff** (2.65), **Dead wood and roots** (2.0) and **Soil** (1, no response). The values are CBM-CFS3's, which gives no error for them; published values for decomposition run from about 1.4 to 3. Changing one runs Carbon Flows, the spin-up and the stock maps again.

With the soil at 1, upland soil decays at the same rate in every ecodivision and every year, while forested wetland soil already has a Q10 of 2.0 for its yearly response (a setting of its own on the Wetland Methane page, which this soil Q10 does not change). With a soil Q10 above 1, upland soil decays more slowly in cold ecodivisions and its CO2 release follows each year's temperature. To compare values, use the set **Decomposition response** on the Ensemble page (section 3.11): a member with Q10 1.4 for litter and dead wood, one with 3.0, and one with a soil Q10 of 2.0.

**CO2 fertilization** (under Projection climate; left alone by default) is how much growth gains from rising CO2 in projections: None, Low, Central or High. It does not act in the historical years. It is normally chosen on the Climate page of each Projection Climate scenario (section 7.3.1), where Central is the default, and left alone here it still is. A choice here is this Build's own: every Projection Climate scenario built on this Build's result uses it, in place of the choice on that scenario's page. Use it to give an ensemble member a low, a high or no CO2 response (section 3.11). A Build that differs only in this runs no Build stage again.

**Climate response draws in the run** (blank by default) is for uncertainty in the fitted responses themselves, first the tree-ring response. An ecodivision's coefficients are the pooled mean of the fits at its tree-ring sites, so they carry the error of a mean over sites that differ. The package holds 20 draws of them: each draw takes the sites of every ecodivision again with replacement and pools them the same way. With a number here and **Forest growth** set to **Tree ring**, iteration 1 of a run uses draw 1, iteration 2 draw 2, and the iteration after the last draw the package's own coefficients. The Build, and each Projection Climate scenario on its result, then writes one forest growth map per draw beside each year's own, so an iteration of a projection keeps the coefficients its historical iteration had. These maps take disk space: one per forest growth flow group, year and draw.

The spread between draws is small, 5 to 15 percent of the precipitation response in most ecodivisions, because it is how well this one response is known, not whether it is the right one. The choice of method matters more (NCEAS NPP swings about twice as much as Tree ring), and is compared with an ensemble: the set **Climate sensitivity** on the Ensemble page has a member with NCEAS NPP growth (section 3.11). An ecodivision with fewer than ten tree-ring sites takes the pooled national coefficients (Marine, with three sites, and Savanna, with none). What is not known there is how far the ecodivision's own response lies from the national one, so its draws take the spread found between the ecodivisions that have coefficients of their own: each draw adds to the national value the departure of one of them, picked at random, from their mean. That spread is about ten times wider than elsewhere, half the precipitation response itself, which is the honest size for a response borrowed from other regions. The same number also acts on Non-forest growth set to RAP fit: the package holds 20 draws of the RAP fit coefficients, each made by taking the grass and shrub sample windows of every ecodivision again with replacement, whole windows with all their years, and fitting them the same way. Their spread is narrow where an ecodivision has a hundred or more windows and wide where it has few (Hot Continental, Subtropical, Warm Continental). The Build and Projection Climate write one non-forest growth map per draw as well. The Q10 values have no draws. If **FIA draws in the run** (section 3.5) or **Non-forest draws in the run** (section 3.7) are also set, give the same number in each.

### 3.5 Growth Curve Options

1. Choose **Growth Curve Options**.
2. **Fit new curves** (default): stage 2 fits merchantable volume and live-tree carbon curves to FIA for every ecodivision and forest type in CONUS, about 13 minutes. One fit can serve many Builds. P26 does not fit its own; it copies them (step 3).
3. **Copy from another library**: reuse the curves of a library fitted with the same forest type classes. Set **Source library** (Browse...) and, optionally, the **Result scenario Id** (blank = the newest result in that library with curves). Takes seconds; keep stage 2 in the pipeline, since stage 2 makes the copy. P26 copies from a national growth library, with the Result scenario Id blank.
4. **FIA data**: where the FIA plot conditions come from. **USGS condition tables** reads the two summary tables (FIA Carbon Summary and FIA Disturbance Summary in Data Sources); **FIA DataMart** derives the same fields from the raw FIA tables of all states (FIA CONUS in Data Sources), and reproduced the USGS curves within 1% in testing. Here FIA DataMart: it needs only FIA CONUS, which the dead wood calibration reads anyway (section 3.7). Leave **Down dead carbon** at *Adjusted to field measurements by state*, and the fitting settings at their defaults.
5. **FIA plot resampling**: leave **Seed** blank for a single Build; the fits then use the plots as sampled. The seed is for an ensemble of Builds (section 3.11). FIA plots are a sample of the forest, so every fit to them has sampling error. With a seed (a whole number from 1 to 1,000,000), each plot is counted zero, one or more times, by a draw set by the seed and the plot's own number, and every fit of the Build uses the same counts: the growth curves, the carbon curves and shares, site productivity, the dead wood and snag calibration (section 3.7), and the stand ages matched to FIA plots. Builds that differ only in the seed show how much the sample matters. Curves are copied from another library only when it holds a fit to the same draw: a result fitted with the same seed, or that draw of a national growth library (next step). Otherwise the Build fits its own, and the run log says so.
6. **National growth library**: leave **Draws to fit** blank in a library that holds a model. It is for a library whose job is to supply curves to other libraries, so the fitting is done once and every library uses the same curves. There, with **Fit new curves** and the seed blank, set the number of draws (1 to 100). Stage 2 fits its own curves to the plots as sampled and then the curves of draws 1 to that number, all in one run on the machine's cores; draw 7 is resampling seed 7. The draws are kept in the four **FIA Draws** sheets of the result. A Build in another library that copies from this one gets the draw of its seed: seed 7 copies draw 7, and no seed copies the curves of the plots as sampled. The Build's own FIA fits (site productivity, dead wood) use the same seed, so they agree with the copied draw. Keep the national growth library in a folder of its own inside Data Sources Home (for example national-growth), beside the data it was fitted to, so every library on the machine copies from the same place. It needs no study area and no other stage: a new library with one scenario whose pipeline is stage 2 alone.
7. **FIA draws in the run**: with **Copy from another library** and the seed blank, a number here (1 to 100) makes each iteration of a run use its own draw of the FIA plots, so one run shows the sampling error of the plots and no member Builds are needed for it. The source library must hold at least that many draws (a national growth library, above). Iteration 1 uses draw 1, iteration 2 draw 2, and so on; the iteration after the last draw uses the plots as sampled, and so does every later one, so run as many iterations as draws, or one more to see the as-sampled result beside them. Each draw brings its own growth curves, growth and turnover rates, dead wood decay calibration, spin-up and starting stock maps. The site productivity multipliers and the stand age map stay those of the plots as sampled. A projection carries each draw on when its historical run kept every iteration's maps (chapter 6, How the projection starts). The Build takes longer by one decay calibration and one spin-up per draw (about 3.5 minutes per draw on a one-county library), and the result holds one set of stock maps and rate rows per draw. P26 uses 10.

The **Fitting settings** apply only when fitting; leave them at their defaults.

![The Growth Curve Options page: Growth Curve Options marked 1, Fit new curves 2, Copy from another library, chosen, 3, with the source library, a blank result scenario Id and FIA draws in the run 10 outlined, and the FIA data group, greyed, marked 4; the fitting settings and the national growth library group are greyed too](images/fig-3.10.png)

*Figure 3.10. Growth Curve Options for P26: curves copied from a national growth library, with 10 FIA draws in the run. The groups that apply only when fitting are greyed.*

#### 3.5.1 Growth curves as a scenario of their own

The growth curves do not depend on the study area: stage 2 fits them for every ecodivision and forest type in CONUS. So they can be fitted once, in a scenario that runs stage 2 alone, and every Build in the library can use that result instead of fitting its own. This saves about 13 minutes per Build and guarantees that all Builds use identical curves.

**Make and run the Growth Curves scenario (once per library):**

1. Right-click the **Definitions** project and choose **New > Scenario**. Name it `Growth Curves` and describe it, for example: `FIA growth and live-tree carbon curves for CONUS (stage 2 alone), shared by every Build in this library.`
2. On its **General > Pipeline** page, add one stage: **2 - Fit Growth Curves**. Leave Dependencies empty.
3. On **LUCAS Core (model builder) > LUCAS Core > Growth Curve Options**, keep **Fit new curves** and the fitting settings (or change them: they apply to every Build that uses this result).
4. Run it (right-click > **Run**). Write down its **Result Id**.

**Use it in a Build:**

5. In the Build's **General > Dependencies** page, add the Growth Curves result.
6. On the Build's **General > Pipeline** page, remove **2 - Fit Growth Curves**. The pipeline becomes stages 0, 1, 5, 3, 4, 6, 7, 8; stage 3 reads the curves from the dependency.

A Build can get its growth curves three ways:

| Way | When to use it | Pipeline |
| --- | --- | --- |
| A Growth Curves scenario in the library (this section) | Several Builds in one library | Build without stage 2, depending on the Growth Curves result |
| Copy from another library (Growth Curve Options) | Curves fitted elsewhere, with the same forest type classes | Build with stage 2, which copies the curves instead of fitting them |
| Fit in the Build (default) | A single Build | Build with stage 2 |

> Refit the Growth Curves scenario only when its inputs change (a new FIA release, or different fitting settings). Rerun the Builds that depend on it afterwards.

### 3.6 Minimum Harvest Age

The Minimum Harvest Age page sets the youngest stand a clearcut or selection cut may take, for each forest type. Its defaults suit most study areas; P26 uses them.

Choose **Minimum Harvest Age** (1), below Growth Curve Options.

- **How stage 6 sets the values.** It starts from the package's values: the 10th percentile of the stand age at which FIA saw each forest type cut (clearcut: 75% or more of the live basal area removed; selection: 10-75%), per ecodivision where FIA has at least 30 cuts. Where the study area's LCMS harvest maps show a type cut younger, it lowers the value to the study area's own: the 10th percentile of stand age at a cell's first cut after the age map's year. Selection is then kept at least 10 years younger than clearcut, and never under 5 years.
- The settings (2). **Study area** (ticked by default): lower the package values to the study area's mapped cuts. **Minimum mapped cuts** (1 km²): the area of first cuts a forest type needs before its own value is used. **Selection younger than clearcut by** (10 yr) and **Selection minimum at least** (5 yr): the selection rule.
- **Rows** (3): a row replaces the value of one forest type and harvest, in every ecodivision or in one. **Add the package values** (4) lists them ready to edit; **Remove all rows** returns to the defaults.

![The Minimum Harvest Age page of the P26 Build: Minimum Harvest Age marked 1, the study area settings 2, the empty rows table 3 and Add the package values 4, with the line No rows: every forest type uses the package values](images/fig-3.11.png)

*Figure 3.11. Minimum Harvest Age at its defaults: no rows, so every forest type uses the package values, lowered to the study area's mapped cuts.*

**What the minimum does.** Projections cut only stands at least this old. In the historical period the recorded cuts are fixed, so stage 6 raises the 1985 age of any cell whose first recorded cut would come before it reached the minimum. A change here therefore also changes the initial ages and carbon.

**Checking it.** Build Results > Minimum Harvest Ages lists the value each forest type and harvest got and where it came from; stage 6's log adds how many start ages it raised. In P26, mixed conifer clearcut is 49 yr (FIA; the maps say 55), fir/spruce/mountain hemlock clearcut 37 yr (the study area maps; FIA 57) and lodgepole pine clearcut 56 yr, and each selection minimum is 10 years under its clearcut. 29,960 cells had their 1985 age raised, by a median 15 years.

**Pathways by ecodivision.** When a value differs by ecodivision, stage 6 writes every transition pathway once per ecodivision. ST-Sim reads a class's ecodivision pathways in place of its all-ecodivision ones, so a class with only its harvest pathways per ecodivision would lose its fire and urbanization pathways there. Mixed conifer has its own FIA value in Mediterranean Mountains, so the P26 Build holds its 605 pathways twice, once for each ecodivision.

### 3.7 Carbon Assumptions

The carbon assumptions are the rates and settings stages 3 and 4 use: how each live pool turns over, how fast each dead pool decays, where high-severity fire and clearcut move carbon, and how the decay calibration is fitted. They are on the Build's **Carbon Assumptions** pages. The first page, **Carbon Method**, picks the method and fills the others with its rows.

1. Under **Carbon Assumptions**, choose **Carbon Method** (1).
2. **Dead organic matter** (2). **FIA measured dead wood** (default) calibrates the decay of snags, down logs, fine woody debris, litter and duff to FIA's measured dead wood in mature stands; snag fall comes from remeasured dead trees, and the fire and clearcut flows are fitted to FIA plots after those events. It needs FIA CONUS in Data Sources. **CBM defaults** uses the CBM-CFS3 default decay and snag fall rates with the LUCAS fire and clearcut flows, as the CONUS 1 km model did. Here FIA measured dead wood.
3. **Soil organic carbon** (3). **gNATSGO** calibrates soil decay so the spin-up's soil carbon matches each ecodivision and forest type's mean gNATSGO soil organic carbon; **CBM defaults** leaves soil carbon to the spin-up. Here gNATSGO. With gNATSGO, the target box under it sets every target as a percentage of the gNATSGO mean (25 to 200; 100 is the map as it is). gNATSGO states no error for a mean, so another value is an assumed range: an ensemble member can use 80 or 120 to show what a lower or higher soil carbon map would do (section 3.11). Below it, Spin-up fire return interval sets what ends a spin-up cycle: LANDFIRE replacement fire (default), or replacement and mixed-severity fire together, which adds the two yearly rates and so gives a shorter interval and less carbon in old wood and soil at the start. A return interval set on the Spin-up page still wins. A Build made before lucasCore 2.6 needs stage 5 again before it can use the second choice.
4. Click **Fill with the FIA measured dead wood rows** (4). Until you do, the line beside the button says the sheets are empty: a run would still use the method's rows, but you could not see or edit them. The P26 Build in Figure 3.12 is at this point; the figures of the filled pages below are from an earlier Build.

![The Carbon Method page of the P26 Build: Carbon Method marked 1, FIA measured dead wood 2, gNATSGO 3, the Fill button 4, and the line beside it, saying the sheets are empty, outlined; between them the gNATSGO target (100), the spin-up fire return interval (Replacement fire) and Non-forest draws in the run (blank)](images/fig-3.12.png)

*Figure 3.12. The Carbon Method page of the P26 Build before Fill: the line beside the button says the sheets are empty, and a run then uses the method's rows. After Fill it says they have rows.*

5. Studio asks before replacing the rows of the other pages. Click **OK** (5).

![The confirmation dialog listing the Carbon Assumptions pages Fill replaces, with OK marked 5](images/fig-3.13.png)

*Figure 3.13. Fill replaces the rows of every Carbon Assumptions page. This screenshot's prompt shows the older names, Non-Forest Growth and Non-Forest Rates, for the two tables of the Grassland, Shrubland and Wetland Carbon page.*

6. The line now reads **Filled with the FIA measured dead wood rows** (6).

![The Carbon Method page after Fill, with the line Filled with the FIA measured dead wood rows marked 6](images/fig-3.14.png)

*Figure 3.14. The pages are filled.*

The other pages now hold the method's rows; edit any of them, or press Fill again to start over. On every page a row for one ecodivision overrides the forest type's all-ecodivisions row.

| Page | What it holds | Filled with (FIA measured dead wood) |
| --- | --- | --- |
| Growth Inputs | Each forest type's FIA forest type groups, growth class, merchantable carbon density, deciduous share and fine root share (stages 2 and 3) | The package values, 31 forest types (fine root share blank: Li et al. 2003) |
| CBM Crosswalk | The CBM-CFS3 ecozone and species type each forest type takes its live turnover and snag rates from | The package crosswalk, 31 forest types |
| Live Turnover | Turnover rates and splits of the live pools, in place of the CBM ones | Stem turnover fitted to FIA mortality, 161 rows; the other rates CBM's |
| Dead Organic Matter Parameters | Base decay rate, reference temperature, Q10 and share emitted of each dead pool | CBM-CFS3 values, 9 pools |
| Spin-up | Return interval, share of past cycles ended by clearcut, last disturbance outside fire perimeters | Empty: LANDFIRE intervals (worked out by the Build), all high-severity fire, clearcut; the page lists them |
| Disturbance Flows | Where high-severity fire, clearcut and drought and insect mortality move each pool's carbon. A fire burns each dead pool as it stood before the fire; the wood and litter it kills are not burned that year | 248 rows fitted to FIA |
| Fire Snag Share | The share of live wood high-severity fire leaves standing, per forest type; the rest goes to down wood, less the small share burned | Empty: the Disturbance Flows rows apply (92% of stems, 84% of branches) |
| Decay Calibration Settings | Mature age, years without fire or cutting, minimum plots and snags, multiplier ranges | 60, 30, 30, 200, 200, 0.05-20, 0.02-50 |
| Mature Age by Forest Type | A forest type's own mature age, and optionally its own years without fire or cutting, for the measured calibration | Empty: every type uses Decay Calibration Settings' values |
| Fixed Decay Multipliers | Decay multipliers you set instead of calibrating | Empty: every pool calibrated; the page lists the Build's multipliers |
| Grassland, Shrubland and Wetland Carbon | Net growth and the yearly flow rates of the grassland, shrubland and wetland classes (stage 3) | The package rows that apply to every ecodivision: 54 rate rows. Net growth and the rates set by ecodivision are read from the package tables |
| Wetland Methane | How much of a wetland's soil and litter emission leaves as methane: targets by class, region and salinity zone, their ranges, the wetland Q10s, the cap and the CO2 equivalent of methane (stages 0, 3, 7 and 8) | Empty: the package targets and settings; the page's own Fill writes the targets and their ranges |
| Wetland Change Carbon | Where the carbon goes when land changes among water, wetland and barren (section 3.10) | Empty: the package shares |
| Carbon Capacity Options | Settings of the carbon carrying capacity that stage 8 maps (section 7.6) | Empty: the package settings |

![The CBM Crosswalk page: CBM Crosswalk marked 7 and the table of forest types with their CBM ecozone and species type outlined](images/fig-3.15.png)

*Figure 3.15. CBM Crosswalk, one of the filled pages.*

![The Decay Calibration Settings page: Decay Calibration Settings marked 8 and its values outlined, mature age 60, 30 years without fire or cutting, 30 plots, 200 snags, 200 plots, multiplier range 0.05 to 20 and soil range 0.02 to 50](images/fig-3.16.png)

*Figure 3.16. Decay Calibration Settings, written out at their defaults.*

**Growth Inputs and Mature Age by Forest Type.** These two pages hold forest type values that the package otherwise supplies. Either page can stay empty: an empty page means the package values, and the Build gives the same result as before.

**Growth Inputs** (9) has one row per forest type (10). The columns are the FIA forest type groups whose plots its growth curves are fitted to, its growth class (east or west, softwood or hardwood), its merchantable carbon density, its deciduous share and an optional fixed fine root share. The page's notes explain each column. **Fill** on Carbon Method writes the package values here. Change any of them, and stages 2 and 3 log every value that differs from the package's. **Reset to the package values** (11) puts every row back.

The FIA groups, merchantable carbon density, fine root share and the lag set by the growth class shape the curves. They reach a Build only when Growth Curve Options fits new curves. The deciduous share and the growth class's softwood or hardwood turnover rates act in stage 3 on every Build.

![The Growth Inputs page: Growth Inputs marked 9 under Carbon Assumptions, the table of forest types with FIA Forest Type Groups, Growth Class, Merchantable Carbon Density and Deciduous Share marked 10, the notes on what the columns mean, and Reset to the package values marked 11](images/fig-3.17.png)

*Figure 3.17. Growth Inputs, filled with the package values.*

**Mature Age by Forest Type** (12) is used by the FIA measured dead wood calibration in stage 3. That calibration fits decay rates to the dead wood of FIA plots in mature stands. A forest type without a row uses the single values from Decay Calibration Settings, which the bold line repeats (13). Give a type its own mature age (14) where it reaches a settled dead wood balance sooner or later than that. Two optional columns, **Ecodivision (blank = all)** and **No Fire or Cutting Within**, are hidden at first. Right-click the table to show them, then use them to limit a row to one ecodivision or to give the type its own window; an ecodivision row wins over the type's all-ecodivisions row.

**Add every forest type** (15) lists each forest type at the single values, ready to edit. A row that keeps those values changes nothing. **Remove all rows** returns every type to the single values. The stage 3 log lists the rows it used and the number of mature plots for each type.

![The Mature Age by Forest Type page: Mature Age by Forest Type marked 12, the bold line giving the single values (mature from 60 yr, no fire or cutting within 30 yr) marked 13, the table of forest types each at 60 yr marked 14, and the Add every forest type and Remove all rows buttons marked 15](images/fig-3.18.png)

*Figure 3.18. Mature Age by Forest Type after Add every forest type: every type at the single value of 60 yr, which changes nothing until a value is edited.*

**Live Turnover** (16) shows every live turnover rate of a forest type and where it comes from. Nothing on it is calibrated by the Build: the rates are CBM-CFS3's for the CBM ecozone and species type the forest type maps to (CBM Crosswalk), softwood or hardwood and the deciduous share from Growth Inputs. With FIA measured dead wood, stem turnover comes from FIA instead: each forest type's yearly mortality on remeasured mature plots (60 years and older), leaving out plots that lost 70% or more of their live carbon, because stand-replacing loss is simulated as fire, harvest or another disturbance. Fill writes these 161 stem rows, for all ecodivisions and for single ecodivisions where FIA has enough plots; an empty page uses the same rows. In P26 stem turnover runs from 0.2% to 3.6% a year, median 1.2%.

Pick a forest type and an ecodivision (17). The line beneath names the CBM ecozone and species type, and the table lists the ten rates with the value used and where it comes from (18). Type a value in **This row** (19) to replace a rate for the forest type, in all ecodivisions or in the one picked; clear it to go back. An ecodivision row wins over the all-ecodivisions row, rate by rate. A sheet with rows uses only its rows, so the first value typed on an empty page writes the 161 FIA rows first, and the page says so. **All rows**, below, lists the sheet itself.

![The Live Turnover page: Live Turnover marked 16, the Forest type and Ecodivision drop-downs set to Douglas-fir and all ecodivisions marked 17, the line naming CBM ecozone Pacific Maritime and species type Douglas-fir, the table of ten rates with Value used and the Comes from column marked 18 (CBM for most, FIA background mortality for stem turnover 0.0069), and the This row column marked 19; All rows below lists the sheet](images/fig-3.19.png)

*Figure 3.19. Live Turnover for Douglas-fir in all ecodivisions: CBM's rates, with FIA's stem turnover.*

**Grassland, Shrubland and Wetland Carbon** (20) holds how the grassland, shrubland and wetland classes grow, shed and decay. Its Growth table (21) gives each class's net growth (Mg C/ha/yr); its Rates table (22) gives the share or yearly rate of each flow. The package values are fitted by ecodivision. Grassland and shrubland growth and soil carbon come from RAP NPP and gNATSGO, and each class's turnover is fitted so that its live carbon matches field biomass from the literature. Emergent wetlands are fitted to regional targets from the literature, with estuarine growth from the USGS tidal marsh NPP map. Forested wetlands grow on an age curve. Fill on Carbon Method, or the page's own **Fill with the package values**, writes them as rows; left empty, the Build uses the same values.

Change a value to override it; a row with an ecodivision or an age applies there only. Net Growth flows split a class's growth among its live pools and must add to 1. For emergent wetlands, a flow named for a pool alone (for example BG Slow ->) is that pool's total yearly loss, and the flows out of it are shares of that loss, adding to 1. Stage 3 checks both and logs how many values differ from the package's. The starting carbon of these classes is still the package's table, so a changed rate acts from the first year but does not change the 1985 pools.

**Non-forest draws in the run.** The grassland and shrubland values are not exact: the productivity and soil carbon they are solved from come from a sample of windows, and the turnover, decay and allocation values come from the literature without stated ranges. On Carbon Method, **Non-forest draws in the run** (1 to 20; blank = none) makes each iteration of a run use its own draw of those values, so one run shows what that uncertainty does. The package holds 20 draws of its grassland, shrubland and emergent wetland tables. For grassland and shrubland, each draw changes two kinds of input and solves the rates and the steady-state pools again:

- **Measured**: the sample windows are drawn again with replacement inside each ecodivision, which gives the sampling error of the windows (not any bias of the RAP or gNATSGO maps). An ecodivision with fewer than 10 effective windows keeps its own value and follows the change of its class's national mean.
- **Assumed**: each literature rate, share and stock target, and the chaparral growth parameters, is multiplied by a factor whose 90% interval is 0.8 to 1.2, one factor per class and parameter. The size of that range is a package default, not a published one.

For the estuarine and palustrine emergent wetlands, every regional target the rates are fitted to is a literature value or an inference without a stated range: productivity, the aboveground share, peak foliage, root to shoot, the two litter pools, soil carbon to 1 m and burial. A draw multiplies each by a factor of the same assumed size (90% interval 0.8 to 1.2), one factor per class, region and target, and fits every ecodivision again. Where estuarine productivity comes from the USGS tidal marsh map, the map's value takes its region's factor. Methane is not drawn here: a draw keeps the package's methane share of what the soil and root litter emit, so methane moves with that emission, and the uncertainty of the methane targets stays with **Uncertainty Draws** on Wetland Methane, which can be set alongside.

Iteration 1 uses draw 1, iteration 2 draw 2, and so on; the iteration after the last draw uses the package's own tables, and so does every later one. Each draw brings its own rates (stage 3) and its own starting pools (stage 8), so an iteration starts at the steady state of the rates it runs with. Rows you changed on this page still override the draw's value for that class and flow in every iteration. Set together with **FIA draws in the run** (section 3.5), the two numbers must be the same; the two kinds of draw are made independently. Fire shares, the forested wetlands' burial and methane targets, and the cropland and pasture rates are not drawn. The file `defaults/stockflow/draws/grass-shrub-drawn-values.csv` in the package lists every drawn grassland and shrubland value beside the package's own, and emergent-wetland-drawn-values.csv in the same folder the drawn wetland targets.

![The Grassland, Shrubland and Wetland Carbon page after Fill: the page marked 20, the Growth table 21 and the Rates table 22](images/fig-3.20.png)

*Figure 3.20. Grassland, Shrubland and Wetland Carbon after Fill: each class's net growth, and the share or yearly rate of each flow.*

**Diagram view.** **Show: Diagram** (23) draws one class as an ecologist would sketch it. Pick the class and ecodivision (24), and an age for forested wetlands, whose rates change with age. The values are the ones the Build uses: the package's, with this page's rows on top, drawn bold. Live pools sit on the left, fast dead pools in the middle and slow pools on the right, above and below the soil surface. Net growth (NPP) enters the live pools from the left, split by its shares. Each box gives the pool's carbon at steady state, where inputs and losses balance, and its turnover time; an emergent wetland pool also gives its total yearly loss, which its outflows share. What a pool releases leaves it as an arrow: curving up from its top right corner to the atmosphere, and for emergent wetlands sideways to water. A curve's or arrow's width is the carbon it carries at steady state; label them with the rates as entered or with the fluxes (25), and hover over one for the rate x stock = flux arithmetic.

The soil and root litter boxes of an emergent wetland have two arrows to the atmosphere: grey for CO2 and, to its left, purple for methane (CH4). The line above the drawing adds what the class releases as CH4, the share of the soil and root litter emission that is, and the class's target and region. The split is the package's unless the Wetland Methane page sets a target for the class or a cap the package share exceeds; then both arrows are drawn bold and the line says so.

The line above the drawing (26) totals the budget: NPP, what leaves as CO2, to water and into deep soil, the steady-state live, dead and soil carbon, and the class's starting pools in the newest Build result. Grassland and shrubland starting pools came from a spin-up with these rates, so the budget lands near them (chaparral in P26: live 7.0, dead 33.8 and soil 75.3 Mg C/ha, against starting pools of 7.0, 29.8 and 74.6), and a changed rate shows its long-run effect in the drawing (27) at once. The emergent wetlands' rates settle well above their starting pools (palustrine emergent live 36 against 4.9 Mg C/ha), a mismatch for the science step to resolve.

![The diagram view for Wetland: Estuarine Emergent in Hot Continental: Show Diagram marked 23, the Class and Ecodivision drop-downs marked 24, the Rates as entered / Fluxes choice marked 25, the budget line (net growth 31.1 Mg C/ha/yr; released as CO2 23.0, to water 5.12, buried in deep soil 3.01; steady state live 37.2, dead 54.9, soil 479.3 Mg C/ha) marked 26, and the drawing marked 27: net growth entering foliage (19.9%) and fine roots (80.1%), turnover to AG very fast (0.798) and BG very fast (0.848), decay to BG slow (0.629) and from it to deep soil (0.192), with CO2 arrows curving up from AG very fast (0.818), BG very fast (0.304) and BG slow (0.661) and water arrows to the right (0.182, 0.068 and 0.147)](images/fig-3.21.png)

*Figure 3.21. The diagram view for estuarine emergent wetland in the Hot Continental ecodivision: 31.1 Mg C/ha/yr of net growth leaves as CO2 (23.0), to water (5.1) and into deep soil (3.0).*

**Wetland Methane** sets how much of the carbon a wetland's soil and litter already emit leaves as methane (CH4) instead of CO2. No carbon is added or lost: in a normal climate year each pool loses what it lost before, and the starting carbon of these classes does not change. In emergent wetland the methane comes from soil and root litter; in the forested wetland classes also from the three forest-floor litter pools. Estuarine forested wetland has no methane yet.

![The Wetland Methane page of the P26 Build, Wetland Methane outlined in the tree: six blank boxes (methane Q10, emergent wetland Q10, forested wetland soil Q10, methane cap, CO2 equivalent of methane, uncertainty draws), the empty tables of methane targets by class and of estuarine marsh by salinity zone, and Fill with the package targets](images/fig-3.22.png)

*Figure 3.22. Wetland Methane left as it comes: blank boxes and empty tables, so the Build uses the package values.*

Each class has a methane target in Mg C/ha/yr as CH4, taken from the literature by class and region. The Build turns a target into a share of what the class's source pools emit, and holds that share at the cap (30%). Where the cap binds, the class releases less than its target and stage 3 says so in the run log.

**Forested wetland.** Stage 3 sets a forested wetland's share on the stands the library has: the stand ages of its cells in the start year (stage 5's maps), or one disturbance cycle where the library has no cell of the class. The run log gives the share, the source emission and the cells and mean age behind them. The target is met in the start year; as the stands age and the climate warms, a run's mean sits above it (about 10% over 1986-2023 in the Louisiana and Great Dismal Swamp tests, 0.30 and 0.29 Mg C/ha/yr against 0.27).

The page has three parts, and anything left empty is the package value:

- **Settings.** The methane Q10 (2.57), the emergent wetland Q10 (1.5), the forested wetland soil Q10 (2.0), the cap on methane's share (0.3), the CO2 equivalent of a tonne of methane carbon (33.5) and the number of uncertainty draws (0). Emergent wetland Q10 acts on what an emergent wetland's litter and soil lose otherwise, and Forested wetland soil Q10 sets the soil CO2 of forested wetlands. A forested wetland's litter and dead wood use the litter and dead wood Q10s of Climate Options (section 3.4), as upland forest does, and the soil Q10 of Climate Options reaches upland soil only. All wetland methane, emergent and forested, uses the methane Q10.
- **Methane targets.** One row per wetland class, or per class and region. A row without a region sets every region of the class; a region's own row wins there.
- **Marsh salinity targets.** An estuarine emergent cell takes the target of the salinity zones LANDFIRE maps in it (fresh and oligohaline, brackish, salt, or salt and brackish together), weighted by their share of the cell, in place of its class target. A cell with no zone keeps the class target.

**Fill with the package targets** writes the package's targets into both tables with their low and high values, so they can be read and changed. A row you enter replaces the package's target and its range together: leave low and high blank for no range.

**Uncertainty.** A low and a high beside a target describe how well that target is known. Set **Uncertainty draws** to a number and each of a run's first iterations up to that number draws every target from its range, most often near the target, and all classes high or low together. The CO2 from the same pools is adjusted to match, so every iteration conserves carbon. Later iterations run at the targets. With 0 draws, the default, the ranges do nothing. The package ranges are a first draft from the literature; some are lopsided, so the average of many draws can sit above or below the target.

**Temperature.** Methane responds to the year's temperature more strongly than CO2 does (Q10 2.57 against 1.5 in an emergent wetland), so in a warm year a wetland loses more carbon and a larger share of it is methane. In a Louisiana coastal marsh test, methane rose about 55% by 2100 under SSP5-8.5. That test used a methane Q10 of 3.83, above the default of 2.57, so the rise with the default is smaller.

**In the results.** Methane is reported in the flow groups Emission: Wetland CH4 (in carbon) and Emission: Wetland CH4 (CO2e). It is part of heterotrophic respiration, so net ecosystem and net biome productivity in carbon are unchanged, and their CO2e versions count methane at its CO2 equivalent.

Run Figures (section 5.6) and Compare Runs (section 7.4) add a **Wetland methane** figure when a run's wetlands released any: methane per year, and net biome productivity as CO2 beside the same with methane at its CO2 equivalent.

Limits to keep in mind: methane follows the yearly mean temperature, not the warm season; water level and marsh elevation are not modelled; and several LANDFIRE types do not separate salt from brackish marsh, so those cells take a value midway.

**Spin-up** (28) sets the history each forest cell's starting carbon is spun up with. Its defaults come from the study area, so the Build works them out: the return interval of stand-replacing fire from LANDFIRE's fire regime maps (stage 5), every past cycle ended by high-severity fire, and a cell outside the fire perimeters of 1900 to the start year starting from a clearcut (stage 8). Fill writes nothing here. The page lists each ecodivision and forest type with its cells and its LANDFIRE interval (29) from the newest Build result, named above the table; before the first Build it shows the package's provisional intervals. Type a value in a shaded column to replace a default: your interval (30), with the interval the run takes beside it (31), or the share of past cycles ended by clearcut and the last disturbance outside fire perimeters (32). **All rows**, below, also takes rows for a forest type in all ecodivisions; an ecodivision row wins over them.

![The Spin-up page with an empty sheet: Spin-up marked 28, the line naming Build result \[53\], and the table of ecodivisions and forest types with cells, the LANDFIRE interval column marked 29, Your interval marked 30, Interval used marked 31, and the share of cycles ended by clearcut and the last disturbance marked 32](images/fig-3.23.png)

*Figure 3.23. Spin-up with an empty sheet: the LANDFIRE intervals of Build \[53\] for each ecodivision and forest type.*

**Fixed Decay Multipliers** (33). Each dead pool decays at CBM-CFS3's rate for its temperature times a multiplier, which stage 3 calibrates for each ecodivision and forest type: snags, down logs, fine woody debris, litter and duff to FIA's measurements in mature stands, and soil to gNATSGO (with CBM defaults the multipliers stay 1). Fill writes nothing here. The page lists the newest Build result's multipliers (34), with where each was fitted and how many FIA plots it rests on. To fix one instead, select it and press **Fix the selected value** (35): a row with the calibrated value appears in the rows table (36), ready to edit. A fixed value is shaded on the page, and the pools fitted after it (snags, then down logs; fine woody debris, then litter, then duff; then soil) refit around it at the next Build. In P26 snags, down logs and fine woody debris are fitted per ecodivision (1.65, 0.82 and 2.26 in Mediterranean Mountains), litter and duff per forest type.

![The Fixed Decay Multipliers page with an empty sheet: Fixed Decay Multipliers marked 33, the line naming Build result \[53\], the table of ecodivisions and forest types with Fitted at, FIA plots and the multipliers for snags, down logs, fine woody debris, litter, duff, forest floor and soil marked 34, the Fix the selected value button marked 35, and the empty rows table marked 36](images/fig-3.24.png)

*Figure 3.24. Fixed Decay Multipliers with an empty sheet: the multipliers Build \[53\] calibrated for each ecodivision, forest type and dead pool.*

**Carbon Capacity Options** has one choice: whether natural grassland, shrubland and barren land counts in the carbon carrying capacity as its own class (the default, following the annual NLCD) or as forest on the share of its pixels that LANDFIRE BpS maps as forest potential. Section 7.6 describes the capacity and what the choice changes. It takes effect at the next Build, or when stage 8 is run again on the Build result.

![The Carbon Capacity Options page of the P26 Build, Carbon Capacity Options outlined in the tree: the note on the carbon carrying capacity, and natural grassland, shrubland and barren land counted as Its own class (annual NLCD)](images/fig-3.25.png)

*Figure 3.25. Carbon Capacity Options at its default.*

> **Changing the method later.** Pick the other method and press **Fill** again: the pages then hold that method's rows. Changing the method without pressing Fill keeps the rows that are there, so a run would mix, for example, CBM default decay with the fitted fire flows.

> **Sharing one set of assumptions (advanced).** The Carbon Assumptions pages appear on every scenario. To share one set among several Builds, fill them on a scenario of their own and add that scenario as a dependency of each Build, leaving the Builds' own Carbon Assumptions pages empty: a Build's own rows win over a dependency's.

### 3.8 Land Cover Crosswalks

The crosswalks tell stage 5 which state class each land cover code becomes: forest types (state classes 100-999) from LANDFIRE EVT or the USFS forest type groups, grassland and shrubland types from RCMAP, wetland types from C-CAP.

1. Choose **Crosswalks > Land Cover Crosswalks**.
2. The table opens filled in with the package's crosswalks, one row per source code (about 920 rows). Leave them as they are, or change a **State Class** to send a code somewhere else; stage 5 logs every row that differs from the package default. A blank State Class marks a code with no LUCAS state class, not used by stage 5 (the Note says why).
3. **Reset to package defaults** puts every row back.

![The Land Cover Crosswalks page of the P26 Build: Land Cover Crosswalks marked 1, the crosswalk table of source, code, description, state class and note 2 and Reset to package defaults 3, with the line Filled in from the package defaults](images/fig-3.26.png)

*Figure 3.26. Land Cover Crosswalks, filled in from the package defaults.*

Save the library (**File > Save**) before running.

### 3.9 Drought and insect mortality

A Build maps high-severity drought and insect mortality in the historical period: stands that lost most of their live trees with no fire and no cutting. It is on by default and needs no setting. Partial mortality is not part of it; that is in the yearly background rate of the growth curves and stem turnover.

![The Mortality page of the P26 Build, Mortality outlined in the tree: Map drought and insect mortality ticked, events placed by Ranked selection, the table of canopy-loss lines by western ecodivision, and blank boxes for one line, the pinyon/juniper line and the minimum stand age](images/fig-3.27.png)

*Figure 3.27. The Mortality page at its defaults, as P26 uses it.*

**Where it applies.** In the eleven western ecodivisions. East of them the Build writes no events: the mapped stress classes are almost absent there, and the heavy conifer mortality FIA records in the East is mostly from weather, competition and unknown causes.

**How an event is mapped.** Stage 6 marks a 30 m pixel in the first year that all of these hold:

1. It is softwood forest: a softwood forest type group in the USFS map, and five years before it was NLCD forest with tree canopy cover of at least 20%.
2. LCMS shows its Insect, Disease or Drought Stress class, or Desiccation, in at least one of the five years to that year.
3. Tree canopy cover has fallen by at least the line of its ecodivision, as a share of its value five years before.
4. Neither MTBS nor LCMS shows fire, tree removal or another named cause from five years before to the year after.

The line is shipped with the package, one per ecodivision, set so the area flagged matches the share of FIA stands that lost 70% or more of their live carbon between visits: 0.31 in the Temperate Steppe Mountains, 0.25 in the Marine Mountains, 0.40 in the Mediterranean Mountains, 0.33 in the other western ecodivisions, and 0.47 for pinyon/juniper.

**How it is placed on the grid.** Each year the cells are ranked by their share of marked pixels and taken from the top until their area equals the year's marked area. Those cells get 1 in the transition map and all others 0, so every iteration of the historical run has the same die-off in the same cells. A cell with fire, harvest or land-use change that year is not taken. Area that does not fill a whole cell carries to the next year.

**Years.** 1990 to 2023: tree canopy cover starts in 1985 and the rule looks five years back, and the product ends in 2023. The first year also holds the die-off of the years before it, so its cells are dealt over 1986 to 1990; the year a cell gets within those five is assigned, not observed.

**What happens to a cell.** It moves to its forest type's Disturbed class with its age reset, as after high-severity fire, and returns to forest by the same rules. By default 83% of each live tree pool moves to dead pools (stems and branches to snags, foliage to litter, roots to dead roots and litter) and nothing is emitted in the event year. The shares are the rows named **Drought and insect mortality** under **Carbon Assumptions > Disturbance Flows** (section 3.7).

**Data.** The study area needs USFS Tree Canopy Cover, LCMS, Annual NLCD and the USFS forest type groups for 1985 on. Tick them on the Data Download page (section 1.6.4). A Build in the West stops and says which is missing.

**The Mortality page.** Under LUCAS Core > Build, after Natural Change. The page explains each setting and lists the line shipped for every ecodivision. Leave it blank for the defaults.

| Setting | What it does | Blank means |
| --- | --- | --- |
| Drought and Insect Mortality | Turns the event on or off | On |
| Placement on the Grid | Ranked selection, or Fraction as probability: each cell's marked share is its chance, as fire and harvest are placed | Ranked selection |
| Canopy Loss That Counts as High Severity | One line used in place of the shipped ones, in every ecodivision that has one | The ecodivision's line |
| The Same for Pinyon/Juniper | The line for pinyon/juniper | 0.474 |
| Minimum Stand Age | The youngest stand that can take the event | 20 years |

**Checking it.** The stage 6 log has a line beginning *Drought and insect mortality* with the area marked, placed and set aside, and the highest years. **Build Results > Historical Transition Summary** lists the area by year, and the disturbance history figure (section 4.5) shows it beside fire and harvest. In a test on the Southern Sierra Nevada at 300 m, the Build placed 238 km² over 1986 to 2023, with 32, 48 and 33 km² in 2016, 2017 and 2018, and a historical run realized 99.5% of it.

**In a projection.** The event continues after the historical end at the rates of the record, unless **Projection > Mortality** on the Projection Setup says Off. Each iteration fills the projection years with blocks of consecutive historical years (5 by default), so an outbreak of several years stays together. A drawn year gives each softwood forest type of an ecodivision the share of its standing forest that had the event that year. It is a rate on the forest that still stands and is old enough, so the area falls as forest is used up and comes back as it regrows. If the Build has the event off, or mapped none, the projection has none either.

The Mortality page of the Projection group has these settings. Leave it blank for the defaults.

| Setting | What it does | Default |
| --- | --- | --- |
| Historical rates or Off | Whether the event continues in the projection | Historical rates |
| Years drawn together | The length of a block. Longer blocks keep long outbreaks whole; shorter blocks give more variety between iterations | 5 |
| Reference years | The historical years the blocks come from. The rate has risen over the record, so these years set the projected amount more than any other choice | The reference period of Run Settings |
| Where it falls | Clustered: a surface fitted to where the events fell, the patch sizes of the record, and spread from the die-off of the three years before. Or random cells. Neither changes the amount. Tick boxes list the six covariates the surface may use (tree canopy cover, elevation, slope, and the temperature, precipitation and vapour pressure deficit normals); untick one to leave it out | Clustered |
| Timing and Amount | As this setup draws them, or from the Projection Climate result (below) | As this setup draws them |

The stage 9 log has lines beginning *Drought and insect mortality*. **Projection Results > Projection Rates** lists the units and their mean yearly area, and **Projection Schedule** lists the years drawn (sampling set Mortality).

**Exploring a climate response.** By default the blocks fall with no regard to the climate of the projection, so every climate future gets the same event. We looked for a climate signal in the record of 1991 to 2022 across 35 western pyromes. It is there, but weak: dry years have somewhat more mortality than wet ones when all pyromes are pooled, and a single region's record cannot rank its own years. That is not enough to fit a response, so two settings on a Projection Climate scenario let you explore one. To switch them on:

1. On the Projection Setup's **Projection > Mortality** page, set Timing and Amount to *From the Projection Climate result*, and run the setup. The setup still draws the blocks and holds no climate, so it serves any number of climate futures.
2. Make the Projection Climate scenario depend on the Build result and, above it, on that Projection Setup result (add the Build first; section 7.1, step 2). Without the setup result, stage 11 stops with an error that names it.
3. On the Projection Climate scenario's **Projection > Mortality and Climate** page, set one or both sliders, and run it.
4. Make the projection depend on the setup and the Projection Climate result as usual.

Every projection from a setup switched this way needs a Projection Climate result made this way. Without one ST-Sim stops and says a distribution has no external variable values. With both settings at zero or blank the blocks stay as the setup drew them.

| Setting | Range | What it does |
| --- | --- | --- |
| When: outbreaks placed in dry periods (timing strength) | 0 to 1 | Places the more severe blocks in the dry periods of the climate run. At 0 they stay as drawn; at 1 the worst block always falls in the driest period. About 0.3 matches the record: the driest third of years has roughly 1.3 to 1.6 times the mortality of the wettest third. Each iteration keeps exactly the years it drew, so its total does not change, only when it falls |
| How much: the event raised in dry periods | 0 to 200% | Raises a year's rate by this percentage, scaled by the depth of its dry period. Depth 1 is a dry period as deep as the deepest of the climate run's own historical years; half as deep gets half the percentage; the most is twice the percentage. Years that are not dry are unchanged. It is an assumption to explore: the record does not say what the value should be |

Each setting is a slider in steps of 5 with a box for any value, and a sentence under it says what the value now set does. In trials on three pyromes with timing at 0.3, an increase of 50% raised the total over a projection by roughly 10 to 20%.

**What dry means here.** Dryness comes from the chosen LOCA2 run: the yearly water deficit of the forest open to the event, averaged over the 7 years ending in each year, and compared with the 30 years around that year. A dry period is dry against its surrounding years. A climate that dries steadily does not, by that alone, count as a dry period: the forest is taken to adjust to the climate it has had.

**Checking it.** The Projection Climate log has lines beginning *Mortality and Climate*: the share of dry years, the deepest dry periods, the rate of the driest third of years against the wettest, and the change in the mean rate. **Projection Results > Mortality and Climate by Year** lists each year's water deficit, dryness, depth, multiplier and rate. In a test on the Southern Sierra Nevada (SSP2-4.5, timing 0.3, increase 50%, 10 years by 3 iterations) the area of the event each year followed the placed year's rate times its percentage.

**Limits.** With only the timing setting, a climate run with more droughts gets the same total mortality, placed differently. Some outbreaks followed a dry period by several years (the Colorado Rockies in 2007 to 2012); the placement has no lag, because lags of 0 to 10 years did no better across the West than none. Dryness is one series for the study area. A full-length projection with many iterations has not been run on these settings.

### 3.10 Change among water, wetland and barren

A Build maps change among water, wetland and barren in the historical period: marsh that becomes open water, water that becomes marsh or bare ground, reservoirs and lakes that draw down and refill, and wetland and barren trading places. It is on when the study area has USGS DSWE annual open water, and needs no setting.

**Data.** Tick **USGS DSWE annual open water** on the Data Download page (section 1.6.4). It is read for the study area from the USGS public bucket, one file a year from 1984. The Build also uses the Annual NLCD. Without the DSWE files the stage 6 log says the change is off, and the Build maps none.

**How a change is mapped.** Stage 6 applies one of two rules to each 30 m pixel:

- **Beside wetland** (a pixel the Annual NLCD calls wetland in any year): DSWE open water decides whether the pixel is water. A change counts only once the pixel has stayed on the other side of 50% open water for five clear years, and is dated to the first of them. A marsh edge that floods and drains produces nothing.
- **Away from wetland**: the Annual NLCD decides alone. A pixel turns to water, or back to land, in the first of two years running the NLCD says so. DSWE is not used here, because it reads ice-covered mountain lakes as land and bare high ground as water.

Land that leaves water away from wetland becomes Barren, whatever the NLCD calls it, so an exposed reservoir bed does not grow carbon for a year and lose it on refill. Beside wetland it becomes wetland or Barren as the NLCD reads it. New wetland is emergent, estuarine or palustrine by the nearest wetland type of stage 5.

**How it is placed on the grid.** As drought and insect mortality (section 3.9): each year the cells are ranked by their share of changed pixels and taken from the top until their area equals the year's 30 m area, so every iteration of the historical run is the same. A cell with fire, harvest, mortality or land-use change that year is not taken, and area that does not fill a whole cell carries to the next year.

**Which cells can change.**

| Change | Cells that can take it |
| --- | --- |
| To water | Every wetland class, Barren, and upland forest, shrub and grass |
| To estuarine or palustrine emergent wetland | Water and Barren |
| To barren | Water and emergent wetland |

An upland forest, shrub or grass cell becomes water only in a year at least half of its pixels did, which captures a new reservoir. A strip of shoreline inside such a cell is dropped: on a coarse grid it would otherwise turn whole forest cells to water for a lake's yearly rise and fall. Area flagged on cropland, pasture and developed cells is dropped too, because the land-use transitions handle those classes.

**Years.** Changes beside wetland must hold five years, so they end four years before the last year of data. Changes away from wetland run to the year before the last.

**Carbon.** When a cell becomes water, each pool splits three ways in that year: emitted as carbon dioxide, carried to the Aquatic stock, or left in the cell under water. The shares are on **Carbon Assumptions > Wetland Change Carbon**. Leave a field blank for its default.

![The Wetland Change Carbon page of the P26 Build, Wetland Change Carbon outlined in the tree: nine blank fields, the shares emitted as CO2 and carried to Aquatic for coastal and inland top-metre soil and plants and litter, and the yearly release from flooded forest, each with its default and range](images/fig-3.28.png)

*Figure 3.28. Wetland Change Carbon with every field blank: each share at the default named beside it.*

| Case | Pool | Emitted | To Aquatic | Stays |
| --- | --- | --- | --- | --- |
| Coastal (estuarine classes) | Top-metre soil | 40% | 10% | 50% |
| Coastal | Plants and litter | 75% | 25% | 0% |
| Inland (every other class) | Top-metre soil | 10% | 0% | 90% |
| Inland | Plants and litter | 100% | 0% | 0% |

Deep soil, peat and black carbon stay with the cell. Only the coastal soil emission has a published basis; the other shares are judged values, and each field shows its range.

Where forest floods, tree stems and coarse roots are not emitted. They move to the standing dead stem and dead coarse root pools, and Water cells release those pools at 1% a year (the last field on the page; range 0.5 to 5%). No measured rate for flooded or salt-killed trees was found, so this default is a judged value. A Water cell has no other carbon flow. A marsh that becomes barren has its plants die into litter, with nothing emitted that year. From then on a Barren cell releases its litter and dead wood to the atmosphere each year, from about 80 to 90% of the fastest litter to 3% of standing dead stems, so the litter is gone within a few years. Its soil has no flow: it stays as it was when the cell became barren. Water or barren that becomes wetland starts with no plants and grows on the wetland flows of its ecodivision.

**Checking it.** The stage 6 log has lines beginning *Water, wetland and barren change* and *Wetland Change*, with the 30 m area of each change and, for each transition, the area flagged, dropped, moved to other cells and placed. **Build Results > Historical Transition Summary** lists the area by year. In a test on the Southern Sierra Nevada at 300 m, water went from 124 km² in 1985 to 113 km² in the 2014 drought and 115 km² in 2023, with 43 km² placed to water and 53 km² to barren over 1986 to 2023.

**Limits.** The change is in the historical period only; a projection does not continue it. It was tested on two study areas, and the coastal result is not yet compared with an independent land-loss record.

### 3.11 An ensemble of Builds

A Build can list other credible ways to start the model, and each one becomes a Build of its own. Together they are the Build ensemble. The spread among their results shows how much the starting maps and carbon depend on choices such as the stand age map or the dead wood method.

**The page.** On the Build scenario open **LUCAS Core > Build > Ensemble**. The first card, This Build, holds the Build's own value of every setting a member can change. A change there is a change to this Build, the same as on the setting's own page, so one Build can be set up from this page alone; the other pages say more about each setting. Where the Build takes a page from another scenario it depends on (the Carbon Method of a Carbon Assumptions scenario), the card shows that scenario's values and names it. A change then copies that page into the Build with the change, and says so; the other scenario stays as it was, and a later change to that page there no longer reaches this Build. If you change the carbon method here after the Carbon Assumptions pages were filled, press Fill on the Carbon Method page (section 3.7). Soil carbon left alone follows the carbon method: gNATSGO with FIA measured dead wood, the CBM defaults with the CBM method. Each member below it is a card with a name and the same settings under eight headings (the table below). Every field is filled in with the value the member will run with: the package default, unless this Build or the member has another, and then it is in bold with the package default named beside it. A number shows its range and default. Change the ones this member should differ in and leave the rest. **Add a member** starts an empty card. **Add this set** adds the members of the set chosen in the list beside it, with every other setting as the Build has it. A set is a group of members for one source of uncertainty. The first is Forest stand age and cover, twelve members on a Build with the package defaults. Six pair each forest type map (TreeMap, LANDFIRE EVT, USFS forest type groups) with each stand age map (TreeMap, NASA CMS), all with ages not matched to FIA plots; the TreeMap pair is the Build itself with matching off. One has the NASA CMS age map with matching on. Five change one thing from the Build: forest from Annual NLCD alone, a tree canopy threshold of 20%, Modal resampling, site productivity off, and stocking off. The six pairs show the effect of the type map, of the age map and of the two together; matching is off there because it moves both age maps to the same FIA ages. The single changes show each effect on the Build as it is, not how two of them act together. The second is Climate sensitivity, eight members. Seven show how large each climate effect is: growth responses off (forest, non-forest and emergent wetland together), decomposition response off (the wetland Q10s with it), both off, no climate effects (both off and no CO2 fertilization), and CO2 off, low and high. The CO2 members differ from the Build only in projections. Climate-driven fire and mortality in a projection are not switched off by any of them. A member with an effect switched off is not a credible Build: use these to see what each effect contributes, not to pool with the other members into one range. The eighth, Growth by NCEAS NPP, has the NCEAS NPP model for forest, non-forest and emergent wetland growth together, in place of the tree-ring, RAP fit and temperature responses: the other credible method. Forest and non-forest are read apart in the results, so they need no member each. With the first set they make 20 members, 21 Builds with the Build itself. The third is Decomposition response: a low and a high Q10 for litter and dead wood (1.4 and 3.0) and a soil that responds to temperature (Q10 2.0), three members. The tool takes a set without the page: --set="Forest stand age and cover". Remove the members that are not credible for the study area, and change any value. The Build itself counts as a member, so a list of 11 gives an ensemble of 12 Builds.

![The Ensemble page of the P26 Build, Ensemble outlined in the tree: the note on ensemble members, Add a member, the list of sets at Forest stand age and cover with Add this set, and the card This Build (the central member) with Show settings; no members yet](images/fig-3.29.png)

*Figure 3.29. The Ensemble page of a Build with no members: P26 is a single Build.*

| Group | Setting a member can change | Package default | Page it is on |
| --- | --- | --- | --- |
| Forest Extent | Forest in the start year | Annual NLCD and tree canopy cover | Forest Cover |
| Forest Extent | Tree canopy cover threshold (percent) | 10 | Forest Cover |
| Forest Extent | Share of a cell's pixels that must be forest | 0.5 | Forest Cover |
| Forest Extent | Land cover resampling | Area-matched | Build Options |
| Forest Type | Forest type map | TreeMap (FIA plots) | Build Options |
| Forest Stand Age | Stand age map | TreeMap (FIA plot stand age) | Build Options |
| Forest Stand Age | Stand age matched to FIA plots | Yes | Stand Age |
| Forest Stand Age | Age of stands with no known age (percentile) | 75 | Stand Age |
| Site Productivity and Stocking | Site productivity | TreeMap site class | Build Options |
| Site Productivity and Stocking | Carbon of a forest cell | By the cell's tree canopy cover | Forest Cover |
| Carbon Assumptions | Carbon method (FIA measured dead wood or CBM defaults) | FIA measured dead wood | Carbon Method |
| Carbon Assumptions | Soil organic carbon method | gNATSGO | Carbon Method |
| Carbon Assumptions | Soil carbon target (percent of the gNATSGO mean) | 100 | Carbon Method |
| Carbon Assumptions | Spin-up fire return interval | Replacement fire | Carbon Method |
| Growth Responses | Forest growth response to climate | Tree ring | Climate Options |
| Growth Responses | Non-forest growth response to climate | RAP fit | Climate Options |
| Growth Responses | Emergent wetland growth response to climate | Temperature | Climate Options |
| Growth Responses | Growth response to CO2 in projections | as each Projection Climate scenario chooses (Central there) | Climate Options |
| Respiration Responses | Decomposition response to temperature | Q10 | Climate Options |
| Respiration Responses | Q10 of litter and duff | 2.65 | Climate Options |
| Respiration Responses | Q10 of dead wood and roots | 2.0 | Climate Options |
| Respiration Responses | Q10 of soil | 1 | Climate Options |
| Respiration Responses | Q10 of emergent wetland litter and soil | 1.5 | Wetland Methane |
| Respiration Responses | Q10 of forested wetland soil | 2.0 | Wetland Methane |
| Respiration Responses | Q10 of wetland methane (emergent and forested) | 2.57 | Wetland Methane |
| Sampling Error | FIA plots resampled for the whole Build (any number) | no resampling | Growth Curve Options |
| Sampling Error | FIA draws in the run | none | Growth Curve Options |
| Sampling Error | Non-forest draws in the run | none | Carbon Method |
| Sampling Error | Climate response draws in the run | none | Climate Options |

The defaults need TreeMap and tree canopy cover in the data home.

The **FIA plot resampling seed** (on the page: FIA plots resampled for the whole Build) changes no choice. FIA plots are a sample, and a number here makes the member fit everything on one resample of them. The number only names the resample: 1 and 2 are two different resamples, and the same number always gives the same one. Members that differ only in this number are fitted to different draws of the same FIA plots (section 3.5), and their spread is the sampling error of the plots. A member with a seed fits its own growth curves, so it takes about 13 minutes longer than a member that copies them; two members with the same seed share one fit.

**FIA draws in the run** puts the same sampling error inside one member instead: its run uses a different draw in each iteration (section 3.5). Use it in place of seed members when the draws come from a national growth library; a member cannot have both a seed and draws in the run.

**Making the member Builds.** The page only holds the list. The member Builds are made from it by a tool, run with Studio closed and no run active in the library:

```
Rscript tools/new-ensemble.R <library.ssim> --build=<id of the Build scenario> --dry-run
```

With `--dry-run` the tool prints the Builds it would make and changes nothing. Without it, each member becomes a Build scenario named after the Build with the member's name in square brackets, for example *Build \[Dead wood CBM defaults\]*. It is a copy of the Build with the member's settings changed and nothing else, and its description says what was changed, from what, to what.

The whole list is checked before any scenario is made. The tool stops, and says why, on:

- a value outside a setting's choices or range;
- a member that changes nothing, because the Build already has that value;
- two members that would be the same Build;
- a setting that would not act, such as a canopy cover threshold while forest is Annual NLCD alone.

A member scenario that already exists stops the tool too. `--replace` deletes it first, with its results.

**Running them.** Run the Build itself first. A member Build then copies every stage its change does not reach, from the Build's result or from another member's (section 4.6), and runs the rest. Run a member like any Build, or add `--run` to the tool to run each member after it is made, one after another. Run the members in turn, not at the same time: two Builds running at once in one library lose each other's reads and writes, and a member can only copy from a result that is finished.

On a Puget Lowlands test at 150 m the Build took 88 minutes. The member with CBM default dead wood took 30 minutes and copied six of the nine stages. The member with another age for stands of unknown age took 58 minutes and copied five.

| Member | Stages that ran | Starting carbon |
| --- | --- | --- |
| The Build | all nine | 0.41 Pg C; forest live 116, dead organic matter 30 Mg C/ha |
| Dead wood CBM defaults | Carbon Flows, Initial Stocks, Initial Stock Maps | 0.45 Pg C; forest dead organic matter 68 Mg C/ha |
| Unknown age 90th percentile | Initial Conditions, Carbon Flows, Historical Transitions, Initial Stock Maps | 0.41 Pg C; forest live 118 Mg C/ha |

**Comparing them.** A second tool puts the Builds of the ensemble side by side. It only reads the library:

```
Rscript tools/ensemble-report.R <library.ssim> --build=<id of the Build scenario> --out=<file.csv>
```

It takes the newest finished result of the Build and of each member and prints one line for each, then the lowest, the highest, and the spread as a percentage of the Build's value. A member with no finished result is named and left out. Forest here is the classes named *Forest*, so forested wetland is not in the forest columns. Forest mean age is read from each result's final age map.

| Build (Puget Lowlands, 150 m) | Starting carbon (Tg C) | Dead organic matter (Tg C) | Forest mean age (yr) | Forest live (Mg C/ha) | Forest dead organic matter (Mg C/ha) |
| --- | --- | --- | --- | --- | --- |
| The Build | 409.0 | 27.5 | 52.2 | 123.3 | 31.2 |
| Unknown age 90th percentile | 410.5 | 27.8 | 54.4 | 125.1 | 31.5 |
| Dead wood CBM defaults | 446.4 | 61.0 | 52.2 | 123.3 | 70.9 |
| Spread (% of the Build) | 9.1 | 121.5 | 4.4 | 1.4 | 127.5 |

**The record of a member.** The model record of a member's result (Appendix B) says in its supplemental information which member it is, the Build scenario it was copied from, and each setting changed, from what, to what. The record of the Build itself names the members on its Ensemble page.

**The record of the growth curves.** For a Build that copies its growth curves, the model record also says where they came from: the source library's file name, the result scenario copied, the day that result was run, its lucasCore version, how many draws of the FIA plots it holds, and whether the Build copied the plots as sampled or a numbered draw. A library file can be fitted again under the same name, so the result's id and run day are what identify the edition. With **FIA draws in the run**, the record adds which iteration uses which draw. A Build that fitted its own curves to a resampled draw gives its resampling seed. A Build run with an earlier lucasCore has no such sentence until it is run again.

**Limits.** The members are made by the tool, not from Studio. The ensemble covers the starting conditions only: nothing yet runs the historical period for each member, and the report covers the starting conditions, not a run's results. Forest stand age and cover, Climate sensitivity and Decomposition response are the sets so far; more follow.

**Transitions switched off in a run.** The Climate sensitivity members show what climate contributes. The matching test for land-use change, harvest, fire and mortality needs no member Build: the same Build result is run again with those transitions switched off. Both tools that make a run take `--off`: `tools/new-historical.R <library> --build=<Build result> --off=landuse` and `tools/new-projection.R <library> --build=<Projection Setup result> --off=landuse,fire`. The shortcuts are `landuse` (urbanization, intensification, agriculture expansion, contraction and change, wetland change, and the forest gain Annual NLCD maps), `harvest`, `management` (replanting, seeding, site preparation, fuel treatment, wetland restoration), `fire`, `mortality` (drought and insects) and `all`. Any transition group of the library can be named instead, such as `--off="Urbanization,Ag Expansion"`, and a name takes the groups under it. Recovery after a disturbance (Post-disturbance, Succession) stays on with every shortcut and with `all`, so land disturbed before the run still recovers. The run's name and description say what is off. The run gets a transition multiplier of 0, of the type Switched Off, for those groups; the Build, the Projection Setup, the pathways and the targets are not changed. Sea-level transitions use the wetland change types, so `landuse` switches them off too. Switching off one half of a pair (agriculture expansion without contraction) is allowed but is not a balanced land-use scenario. A run with climate effects off and a run with land-use change off, beside the run with both on and a run with both off, show the size of each driver and whether the two act together.

## 4. Running the Build

Running the Build runs its pipeline, stages 0 to 8, one after another, and writes everything into a new **result scenario** under the Build. At 150 m a pyrome takes several hours; the library can stay open, but do not edit the Build while it runs.

### 4.1 Start the run

Save the library first (**File > Save**, or the save button on the toolbar). Then either:

1. Right-click the Build scenario in the Explorer.
2. Choose **Run**.

![The Explorer with the Build scenario right-clicked, marked 1, and Run in its menu, marked 2](images/fig-4.1.png)

*Figure 4.1. Run from the scenario's menu.*

or

3. Select the Build scenario and click **Run Scenario**, the green triangle on the toolbar.

![The toolbar with the Run Scenario button marked 3 and the Build scenario \[1\] P26 - Build selected in the Explorer](images/fig-4.2.png)

*Figure 4.2. Run from the toolbar.*

### 4.2 While it runs

Studio opens the **Run Monitor** tab when a run starts.

1. **Run Monitor** lists each run in progress.
2. **Result Id** is the number the result scenario will have (here 2), and **Status** reads Running. Write the Result Id down: the historical run and the Projection Setup depend on this result.
3. The red square stops the run. A stopped Build leaves an incomplete result. Run the Build again: the stages that finished are not repeated (section 4.6).
4. **Run Log** stays grey while the model runs; the log opens once the run ends (section 4.3).

![The Run Monitor tab marked 1: P26 - Build with Result Id 2 and status Running marked 2, the stop button 3 and the Run Log link 4](images/fig-4.3.png)

*Figure 4.3. The Run Monitor during the Build.*

5. The status bar at the bottom of the window shows a progress bar and the stage running now, for example "1 - Study Area and Strata". The run log (section 4.3) gives the time each stage took.

![The status bar at the bottom of Studio, marked 5, with the progress bar and 1 - Study Area and Strata; the package folder is greyed out here](images/fig-4.4.png)

*Figure 4.4. The stage running now.*

> Keep the library open but leave the Build alone while it runs: SyncroSim runs the stages from the package folder and writes into the library as each stage ends.

### 4.3 The run log

When the run ends, the Run Monitor shows **Done** and its **Run Log** link opens the log (Figure 4.5). Each stage writes what it read, the choices it made, its checks (a line that starts with the stage number and ends in *pass* or *fail*, with the numbers behind it) and the time it took. The end of the log gives the study area's initial carbon from stage 8 (6) and the total run time (7).

![The Run Monitor after the P26 Build: status Done and the Run Log link outlined, and the run log below it scrolled to the end, with the initial carbon line, 0.51 Pg C, marked 6, and SIMULATION COMPLETE with Total simulation time 00:30:18 marked 7](images/fig-4.5.png)

*Figure 4.5. The end of the P26 Build's run log, under the Run Monitor.*

The P26 Build, at 300 m with curves copied from the national growth library, took 30 minutes on a 112-core machine. Stage 3 takes the most, because it calibrates decay once more for each of the 10 FIA draws:

| Stage (pipeline order) | Time (min:s) | Where the time goes |
| --- | --- | --- |
| 0 Stock-Flow Definitions | 0:25 | the stock and flow definitions |
| 1 Study Area and Strata | 0:32 | the study area and strata rasters |
| 5 Initial Conditions | 4:25 | area-matched land cover for 39 years (1.2 min), forest type and age maps |
| 2 Fit Growth Curves | 1:11 | the curves copied from the national growth library, with draws 1 to 10 (fitting them here takes about 13 minutes) |
| 3 Carbon Flows | 13:28 | flow pathways and the decay calibration (0.8 min), then the calibration again for each of the 10 FIA draws (11.0 min) |
| 4 Spin-up and Initial Stocks | 1:47 | carbon by age for each ecodivision and forest type, and one spin-up for each draw |
| 6 Historical Transitions | 4:22 | 30 m disturbance maps and land-use change, 1986-2023 |
| 7 Climate Multipliers | 1:14 | PRISM growth and decay multipliers, 1985-2023, with the growth maps of 10 climate response draws |
| 8 Initial Stock Maps | 2:51 | the 1985 carbon maps, one set for each draw |
| **Total** | **30:18** |  |

### 4.4 Checking the result

The finished run adds a result scenario under the Build in the Explorer, here **\[6\] P26 - Build (\[5\] @ 10-Dec-2026 7:32 PM)**. Everything the stages wrote is in it, and the next steps (Build Figures, the historical run) depend on this result, not on the Build itself.

![The Explorer with the result scenario \[6\] P26 - Build (\[5\] @ 10-Dec-2026 7:32 PM) under the Build's Results folder marked 8, its General Summary page with the Build's description, and the Run Log button marked 9](images/fig-4.6.png)

*Figure 4.6. The result scenario (8) under the Build's Results folder. Its Summary page keeps the Build's description, and Run Log (9) opens the log again at any time.*

**Validation.** Every check a stage runs goes to the result's **LUCAS Core > Validation** page, one row per check with its stage, status and detail. The P26 Build ran 108 checks and all passed. A failed check says what went wrong in its detail; the same line is in the run log.

![The result's LUCAS Core tab with Validation marked 10 at the bottom of the page tree, and the Validation table of Stage, Check, Status and Detail, its Status column marked 11, every row Pass](images/fig-4.7.png)

*Figure 4.7. The Validation page (10) of the P26 Build result: every check passes (11). Hover over a cut-off Check or Detail to read it whole, or widen the column.*

**Numbers worth a look.** Each stage's summary lines in the run log are the quickest check that the Build did what you meant. For P26:

- **Land cover (stage 5, section 3.3.1).** Area in the wrong class 61 km² in 1985 and 91 km² in 2023, a mean of 72 km² (Modal: 1,711 km²). Developed land grows from 876 to 1,121 km², against 876 to 1,108 km² in the 30 m NLCD; 183 km² of cells flip between classes.
- **Forest (stage 5).** 249,798 forest cells, 82.2% of the land; spin-up return intervals (LANDFIRE replacement-severity fire) of 140 to 266 years, median 171.
- **Growth curves (stage 2).** 589 curves (one per forest state class and ecodivision) copied from the national growth library, of which the study area's two ecodivisions use 62; draws 1 to 10 of those 62 are copied with them.
- **Carbon (stage 3).** The decay calibration cut the misfit to FIA measured dead wood by 96% (median of the 62 cells), and the spin-up's soil carbon matches gNATSGO (60 against 60 Mg C/ha). Between the 10 draws, growth to age 100 differs by 9.5% and the snag decay multiplier by 11.9% in the median cell (standard deviation as a percent of the mean).
- **Initial carbon (stage 8).** 0.51 Pg C: live 0.26, dead organic matter 0.07, soil 0.18. Forest means 115, 31 and 66 Mg C/ha. Across the 10 draws all carbon runs from 499 to 510 Tg C (the plots as sampled: 506).

**Initial Stock Summary.** **Build Results > Initial Stock Summary** (12) gives the 1985 carbon by state class: its cells, the share whose last disturbance was a fire, mean live, dead organic matter and soil carbon (Mg C/ha), total carbon (Tg C, 13) and where the stocks came from (the stock curves for forest, fixed values for grassland and shrubland, gNATSGO for wetlands). In P26, California Mixed Conifer holds 253 of the 506 Tg C.

![The result's Build Results > Initial Stock Summary page marked 12: a row per state class with Cells, Share Post-Fire, Mean Live, Mean Dead Organic Matter, Mean Soil, Total Carbon marked 13 and Source; California mixed conifer holds 253 Tg C](images/fig-4.8.png)

*Figure 4.8. The Initial Stock Summary of the P26 Build: carbon in 1985 by state class.*

**Carbon Rates.** **Build Results > Carbon Rates** (14) shows the yearly carbon rates stage 3 wrote, one forest cell at a time. Choose an ecodivision and a forest type (15). The line beneath gives the cell's number of flows and its mean annual temperature. The table (16) lists every live turnover and dead organic matter flow of that cell in flow order:

- **Rate**: the yearly share of the From pool that moves to the To pool, exactly as the run uses it.
- **Pool Total**: all of that pool's yearly losses together.
- **Base Rate, Temperature Effect and Decay Multiplier**: shown for dead pools, whose rate is these three multiplied together, times the share going to that destination.
- **Source**: where each value came from, such as CBM, a calibrated decay multiplier or measured snag fall.

The note at the bottom (17) explains how the columns combine. The page only reads: to change a rate, change its source in Carbon Assumptions and rerun the Build.

![The Carbon Rates page of the P26 Build result: Carbon Rates marked 14 under Build Results, the Ecodivision and Forest type drop-downs marked 15 set to Mediterranean Mountains and the Alder/Maple group, the table of 28 flows with Process, From Pool, To Pool, Rate, Pool Total, Base Rate, Temperature Effect, Decay Multiplier and Source marked 16, its first row the merchantable stem turnover from Live Turnover, and the note on the columns marked 17](images/fig-4.9.png)

*Figure 4.9. Carbon Rates for the Alder/Maple group in the Mediterranean Mountains ecodivision: CBM turnover for the live pools except the merchantable stems, which take FIA's from Live Turnover, calibrated decay for the dead pools and measured snag fall.*

**Minimum Harvest Ages.** **Build Results > Minimum Harvest Ages** (18) lists each forest type and harvest with FIA's value, the study area maps' value and the area of first cuts behind it, the minimum stage 6 used (19) and where it came from (20): FIA, the study area maps, or the clearcut minimum less the selection offset. Rows with an ecodivision hold that ecodivision's own values (section 3.6).

![The Minimum Harvest Ages page of the P26 Build result: Minimum Harvest Ages marked 18 under Build Results, and the table of Ecodivision, Forest Type, Harvest, FIA, Study Area Maps, Mapped Cuts, Minimum Age Used marked 19 and Basis marked 20](images/fig-4.10.png)

*Figure 4.10. Minimum Harvest Ages of the P26 Build: the minimum each forest type and harvest got, and where it came from.*

**Data Sources Used.** **LUCAS Core > Data Sources Used** lists, for each stage, every dataset it read: the stage, the Data Sources column, where it came from (the top of the home, a region folder such as `regions/Pyrome-P26-Northern-Sierra-Nevada`, or a set path), the path, the number of files and their size. A dataset from the home also gets its SHA-256 checksum, taken from the home's `files.csv`; a folder gets one checksum over all its files. Because the home is write-once, these checksums record exactly which data a Build was made from, for a data release or a later check. A Note says when a home dataset's files no longer match `files.csv`, which means a file was changed by hand.

### 4.5 Build Figures: maps and charts of the Build

Stage 12 draws report figures of a finished Build in the format of the lucasFireC2F report: each figure is one PNG headed *Figure N* with a note naming the study area, grid and years, and its panels are lettered (a), (b), (c). The **maps** sit on shaded relief from the elevation file in Data Sources, which runs on in light grey past the study area. Inside it the classes are blended into the relief, with a colour strip or a key under each panel. Panels stand side by side, or one under another when the study area is wide. Up to thirteen figures are drawn, each only when the Build holds what it needs. The maps are the study area and strata, the initial land cover (state class, forest type, stand age, and shrubland years since fire where the Build maps it), how forest starts (regrowth and reforestation), the initial carbon (total, live biomass, soil) and site productivity. Then come a chart of forest stand age and **charts** of area and carbon by state class, the growth curves, the decay calibration, historical land-use change, disturbance, the climate multipliers and the Build's checks. Each comes with a caption ready for a report. Stage 12 reads only the Build's outputs, so it can run in a scenario of its own on the Build result, and takes a few minutes.

**Forest stand age** is a chart of the start year: (a) the share of the forest in each stand age class in the age map, on the FIA plots inside the study area and in the Build; (b) the median stand age of all forest and of each forest type with at least 10 plots. Stand age is the model's least certain input, and this figure is the check on it (section 3.3.2).

A Build whose pipeline does not include stage 12, such as this P26 Build, draws its figures in a scenario of its own on the Build result. A folder keeps such scenarios apart from the Builds and runs.

1. Right-click the Build result (or the **Definitions** project) and choose **New > Folder** (1). Name it `Figures`; it appears under **Definitions**.

![The Explorer with the P26 Build result right-clicked and its menu open at New > Folder..., marked 1](images/fig-4.11.png)

*Figure 4.11. A new folder for the figure scenarios.*

2. Right-click the **Figures** folder, choose **New > Scenario** (2) and name it `Build Figures`.

![The Figures folder right-clicked, its menu open at New > Scenario..., marked 2](images/fig-4.12.png)

*Figure 4.12. A new scenario in the Figures folder.*

3. Add the Build result as its dependency: drag the result, `[6] P26 - Build (...)`, from the Build's **Results** folder onto the new scenario. It appears under the scenario's **Dependencies** folder (3).

![The Explorer with the Figures folder, the \[7\] Build Figures scenario and its Dependencies folder holding the P26 Build result \[6\], marked 3](images/fig-4.13.png)

*Figure 4.13. The Build Figures scenario in its folder, with the Build result as its dependency.*

4. Double-click the scenario and open **General > Pipeline** (4). It lists the Build's nine stages in grey (5), because a dependency supplies its pipeline too: the box **Inherit values from '\[6\] P26 - Build ...'** (6) is ticked.

![The scenario's Pipeline page showing the nine inherited Build stages in grey; Pipeline marked 4, the inherited stages 5 and the ticked Inherit values box 6](images/fig-4.14.png)

*Figure 4.14. The pipeline inherited from the Build result.*

5. Untick **Inherit values** (6). Studio asks what to do with the inherited rows: choose **No Data** (7), which leaves the pipeline empty.

![The Data Options dialog with No Data marked 7, beside Copy Data and Cancel](images/fig-4.15.png)

*Figure 4.15. No Data starts the pipeline empty.*

> Leave the box ticked and this scenario reruns the whole Build. **Copy Data** copies the nine Build stages into the scenario, and you would then have to delete them.

6. In the empty row, choose **12 - Build Figures** as the **Stage**, with **Run Order** 1 (8). Save the library (**File > Save**).

![The Pipeline page with one row, Stage 12 - Build Figures and Run Order 1, marked 8](images/fig-4.16.png)

*Figure 4.16. The Build Figures pipeline: stage 12 alone.*

7. Run the scenario as in section 4.1. The result appears in the scenario's **Results** folder, and its run log lists the figures drawn.

![The Run Monitor with the Build Figures run, result 8, Status Done and the Run Log link outlined](images/fig-4.17.png)

*Figure 4.17. The finished Build Figures run in the Run Monitor. For P26 it took a little over a minute. The warning icon is the package-version note every run shows.*

**Where the figures are.** Double-click the result scenario and open **LUCAS Core > Figures and Analysis > Figures > Build Figures (PNG)**. The page is a figure viewer: pick a figure from its drop-down or step through them, with each caption below (section 8.1). The files are in the library's data folder, under `<library>.ssim.data\Scenario-<result id>\lucasCore_OutputBuildFigure`.

**Export them all to a folder.**

8. Select the result scenario in the Explorer. In the panel below the Explorer, open the **Export** tab (9), select **LUCAS Core > Build Figures (PNG)** (10) and click **Open** (11), then choose the folder to copy the PNGs into.

![The Export tab marked 9, with LUCAS Core > Build Figures (PNG) marked 10 and the Open button marked 11](images/fig-4.18.png)

*Figure 4.18. Exporting every Build figure to a folder.*

> Each figure is drawn only when its inputs exist. A Build without stage 6 has no land-use change or disturbance charts. Without an elevation file the maps have no relief. A strata level with a single unit, such as one state, is not mapped.

The export names each file after its result scenario, for example `scn8.Fig02_land_cover.png`, so figures exported from several Builds can share a folder.

**Examples from the P26 Build.** Four of the figures stage 12 draws for P26 Northern Sierra Nevada (27,338 km² at 300 m, 1985 to 2023):

![Figure 1 of the P26 Build: three maps of the study area, its two FIA ecodivisions, its 17 counties each in its own colour, and its federal lands, on shaded relief](images/fig-4.19.png)

*Figure 4.19. Study area and strata: (a) FIA ecodivisions, (b) the 17 counties, each in its own colour, and (c) federal lands.*

![Figure 2 of the P26 Build: maps of the initial state class, the forest type groups, stand age of forest cells and shrubland years since fire, on shaded relief](images/fig-4.20.png)

*Figure 4.20. Initial land cover in 1985: (a) state class, the twelve largest named, (b) forest type group, (c) stand age of the forest cells and (d) years since fire of the shrubland cells. Grey inside the study area: not forest in (b) and (c), not shrubland in (d).*

![Figure 5 of the P26 Build: maps of initial total ecosystem carbon (506.3 Tg C), live biomass carbon and soil carbon in Mg C per hectare, on shaded relief](images/fig-4.21.png)

*Figure 4.21. Initial carbon stocks in 1985: (a) total ecosystem carbon, 506 Tg C in the study area, (b) live biomass and (c) soil carbon. (a) and (b) are classed in even steps; (c) in classes of roughly equal area, because forest soil starts at its forest type's gNATSGO mean and so bunches between 64 and 72 Mg C/ha.*

![Figure 11 of the P26 Build: four bar charts by year, the area burned by severity, peaking in 2021, the area burned by land type, the area harvested by clearcut and selection, and the area of drought and insect mortality](images/fig-4.22.png)

*Figure 4.22. Disturbance history, 1986 to 2023: (a) area burned each year by MTBS severity class, (b) the same area by land type, (c) area harvested each year by clearcut and selection (LCMS tree removal) and (d) area of drought and insect mortality.*

### 4.6 Running the Build again

A Build that is run again does not repeat the stages that would give the same result. Each stage keeps a record of what it read: its settings and tables, the Data Sources it used with the size and date of their files, and the package's code. The next run of the same Build scenario compares each stage with the records in the scenario's earlier results, failed and stopped ones included. A stage with nothing changed copies its tables and maps from that result. Any other stage runs.

**After a failure.** Fix the cause and run the Build again. The stages that finished are copied, and the Build goes on from the stage that failed. Keep the failed result until the new run is done: it holds the records.

**After a change.** Only the stages that read what changed run again. A change on the Stand Age pages runs stage 5 again; the stages after it are still copied when stage 5 writes the same tables and maps as before. A setting on Build Options runs only the stages that use that setting, and a new stand age map runs only the stages that read it. A path set on the Data Sources page runs only the stages that read that dataset. A fix to one stage's code runs that stage; a new version of the package's shared code runs every stage, and so does a change to the project's definitions, such as a new stratum source or a renamed state class. A new version that changes an option's default, or adds an option that has one, runs only the stages that read that option or the whole page it is on, and the log names the option. A new option with no default runs nothing again.

**What it costs.** A copied stage takes well under a minute: it checks its inputs in the library file and writes its tables. Stages 0, 1 and 5 of a Great Dismal Swamp Build at 150 m took 16 minutes the first time and 2 minutes when run again with nothing changed.

**Seeing what happened.** **LUCAS Core > Build > Build Results > Build Stages** lists each stage of the result as **Ran** or **Reused from result N**, with its minutes. In the run log a copied stage says "not run again" and names the result it came from, then repeats its log lines from that run. A stage that ran says what changed, for example "5 Initial Conditions runs: since result 43, lucasCore\_StandAgeFia changed".

**Turning it off.** On the Build scenario open **LUCAS Core > Build > Build Options** and tick **Rebuild every stage**, at the top of the page. Every stage then runs, and no earlier result is looked at. Untick it afterwards.

**What a stage does not notice.** Tick Rebuild every stage for one run after any of these:

- a new version of R or of an R package;
- a file in Data Sources Home replaced by another of the same size and date;
- a Data Download that adds a closer-fitting region to the home, which a blank Data Source would now read.

A stage looks first at the eight newest results of its own Build scenario, then at the results of the project's other Build scenarios. A copy of a Build with one setting changed therefore runs only the stages that setting reaches (section 3.11). Deleting the results removes what could be copied.

## 5. The historical run

The historical run is an ordinary ST-Sim scenario. It simulates the study area from the Build's start year to its end year (1985 to 2023 for P26) with the transitions, growth curves and carbon flows the Build prepared. Its result is the land-use and carbon history of the study area, and the starting point for projections. No lucasCore stage runs here: the Build result already holds the initial conditions, transitions, flows, multipliers and initial stocks, and the stock-flow definitions written by stage 0. So the scenario needs only three things: a dependency on the Build result, ST-Sim as its pipeline, and the run settings on its ST-Sim tab.

### 5.1 Create the scenario

1. Right-click the Build (or the **Definitions** project), choose **New > Scenario** (1), name it, for example, `P26 - Historical`, and click **OK**.

![The Explorer with the P26 Build right-clicked and its menu open at New > Scenario..., marked 1](images/fig-5.1.png)

*Figure 5.1. A new scenario for the historical run.*

2. Add the Build result as its dependency: drag it from the Build's Results folder onto the new scenario, as in section 4.5. The new scenario (2) shows the Build result under **Dependencies** (3).

![The Explorer with the \[9\] P26 - Historical scenario marked 2 and its dependency on the P26 Build result \[6\] marked 3](images/fig-5.2.png)

*Figure 5.2. The historical run and its dependency on the Build result.*

3. Double-click the scenario and open **General > Pipeline**. As in section 4.5, it first inherits the Build's nine stages: untick **Inherit values** and choose **No Data** (Figures 4.14 and 4.15).
4. In the empty row, choose **ST-Sim** as the **Stage** (4), with **Run Order** 1 (5).

![The Pipeline page of P26 - Historical with one row: Stage ST-Sim marked 4 and Run Order 1 marked 5](images/fig-5.3.png)

*Figure 5.3. The historical run's pipeline: ST-Sim alone.*

### 5.2 Run Control and outputs

The Build result supplies the model and, through stage 0, the map and carbon output settings, which this scenario inherits. It has no Run Control, because the Build stages never run ST-Sim. Set it on this scenario's own **ST-Sim** tab.

5. Open the **ST-Sim** tab (6) and **Run Control** (7). Enter the Build's years and the iterations (8): **Start years** `1985`, **End years** `2023`, **Total iterations** `11`. Tick **Run model spatially** (9). This Build holds 10 FIA draws: iterations 1 to 10 each use one draw, and iteration 11 uses the plots as sampled, the Build's own values. For a Build without draws, one iteration is enough.

![The ST-Sim tab, Run Control page: ST-Sim marked 6, Run Control 7, Start years 1985, End years 2023 and Total iterations 11 marked 8, and Run model spatially ticked, marked 9](images/fig-5.4.png)

*Figure 5.4. Run Control for the P26 historical run.*

> The start year is the initial state the Build mapped, so the first transitions happen in 1986. Transitions are random wherever a multiplier covers only part of a cell, so more iterations give a range of outcomes, at proportionally more run time and disk space. One iteration is enough to check the run.

6. Open **Output Options > Tabular** (10). The Build result supplies this page (stage 0 writes it), so it is greyed as inherited: **State classes every** `1` years (11), **Transitions every** `1` years (12) and **Transition attributes every** `1` years are already ticked, and there is nothing to change. These yearly tables, by stratum, are what the results charts use. If you untick Inherit values, keep all three: Transition attributes holds the costs of management actions, which the Compare Cost Summary reads (section 7.4).

![The Output Options Tabular page, greyed because it is inherited from the Build result: Tabular marked 10, State classes every 1 years marked 11 and Transitions every 1 years marked 12](images/fig-5.5.png)

*Figure 5.5. Yearly state class and transition tables.*

7. Open **Output Options > Spatial** (13). The Build result supplies the maps, so the page is greyed and its **Inherit values** box is ticked: **State classes** and **Ages every** `1` years (14), and **Transitions every** `1` years (15). That is a state class map, an age map and a map of each transition group for every year, which Studio's **Maps** tab can show and animate.

![The Output Options Spatial page, greyed because it is inherited from the Build result: Spatial marked 13, State classes and Ages every 1 years marked 14, and Transitions every 1 years marked 15](images/fig-5.6.png)

*Figure 5.6. Yearly state class, age and transition maps.*

> **Keep the age maps on.** A projection starts from the historical run's final state class, age and stock maps (the Projection Setup's hand-over, chapter 6), so a run without an age map for its last year cannot be projected from. If you untick **Inherit values** to change the page, keep **Ages** ticked.

> Each yearly map of P26 has about 300,000 cells. On a study area with millions of cells, maps every 5 or 10 years are enough to see the pattern of change, even with the filter below; the yearly tables of step 6 still give every year. **Ages every** adds a stand age map, useful for checking how disturbance resets age.

The transition maps are limited by the **transition group output filter**, under **Output Options > Output Filters > Transition Groups** (16). Without it, ST-Sim writes a map for every group: the 23 named groups and an automatic *\[Type\]* group for each of the \~170 transition types. The Build writes the filter, and every run on the Build result inherits it. It lists every group with its yearly **Summary** on, but turns on **Spatial** (maps) and **Spatial Probability** (average probability maps) only for the main families: Urbanization, Intensification, Ag Expansion, Ag Contraction (17), Fire, Forest Harvest, Insect, Ag Change, Post-disturbance, Reforestation and the two management groups (Replanting and Rangeland Restoration), plus the type groups that are simulated on their own: drought and insect mortality, salvage logging, the fuel treatments, the post-disturbance and management types, and the two harvest type groups, *Forest Harvest: Forest Clearcut \[Type\]* and *Forest Harvest: Forest Selection \[Type\]*. ST-Sim writes maps per **transition simulation group** (the Definitions project's ST-Sim tab, **Transition Simulation Groups**). A transition type that no simulation group covers is simulated, and mapped, on its own, so a family's Spatial setting has no effect unless the family is a simulation group. Urbanization and Fire are; clearcut and selection are simulated as separate types, so that projections can target them separately, and their type groups carry the maps. Each map records which type happened in each cell (the severity class of a fire, the intensity of new development). To map another group, set its **Spatial** to Yes here, on the group ST-Sim simulates.

![The Output Filters Transition Groups page, inherited from the Build result: Transition Groups marked 16, and the Ag Contraction row marked 17 with Summary, Spatial and Spatial Probability Yes, while the Ag Contraction type groups below have only Summary Yes](images/fig-5.7.png)

*Figure 5.7. The transition group output filter: maps only for the main families.*

8. Check the carbon outputs under **Advanced > Stocks and Flows > Output Options > Tabular and Spatial** (18). They come from the Build result, which stage 0 filled, so the page is greyed and its **Inherit values** box is ticked. They are yearly stock and flow tables, stock maps of every iteration every year, and average stock and flow maps every year (19).

![The Stocks and Flows Output Options page, greyed because it is inherited from the Build result: Tabular and Spatial marked 18 and the spatial average output, stocks and flows every 1 year, marked 19](images/fig-5.8.png)

*Figure 5.8. Stock and flow outputs inherited from the Build result.*

> Yearly flow maps at fine resolution are large: every flow group, every year. To write maps only in the first and last year, untick **Inherit values** on this page and choose **Copy Data**, which keeps the inherited settings to edit. Then set the spatial average **Stocks every** `38` years (1985 and 2023) and untick **Flows every**. On a run of many iterations the stock maps of every iteration are the larger part: untick the spatial Stocks box to leave them out, and the Spread of carbon figure is then not drawn. The yearly tables are unaffected.

The stock and flow maps are limited the same way, by **Stocks and Flows > Output Options > Output Filters > Stocks** and **Flows**, which the Build also writes. Every stock and flow group keeps its yearly **Summary**, but maps (**Spatial** and **Average Spatial**) are on only for the carbon pools (biomass, dead organic matter, soil and total ecosystem carbon) and the main fluxes (emissions, harvest, mortality and net primary, ecosystem and biome productivity). To map another group, set it to Yes on these pages. The summed groups (Biomass: Total, DOM: Deadwood, Litter and Soil, Total Ecosystem, and the CO2e fluxes) have average maps only; the maps of every iteration are written for the single pools.

![The Stocks output filter, inherited from the Build result: Stocks selected in the tree, and each carbon pool with Summary, Spatial and Average Spatial Yes, while Atmosphere and Aquatic have Summary only](images/fig-5.9.png)

*Figure 5.9. The stock output filter: maps for the carbon pools only.*

### 5.3 Spatial multiprocessing (optional)

A spatial run can be split into tiles that run at the same time, one job per tile, and the results are joined when they finish. Two settings do it: a tiling raster, which the Build result supplies, and multiprocessing turned on for the library.

> ST-Sim's **Advanced > Secondary Stratum Multiprocessing** (*Split by Secondary Strata*) splits only non-spatial runs. A spatial run like this one is split only by the tiling raster.

9. Check the tiling raster. Stage 1 writes `Build-Tiles.tif`, the tiles chosen in Build Options (section 3.3): for P26, 17 grid tiles, blocks of the model grid that each hold about 17,900 of the study area's 303,756 land cells (section 5.3.1). On the scenario's **System** tab (20), **Spatial Multiprocessing** (21) shows it inherited from the Build result (22). To tile differently, untick **Inherit values** and **Browse** to another raster, for example the Build result's `SecondaryStrata.tif` for one tile per county, under `<library>.ssim.data\Scenario-<Build result id>\stsim_InitialConditionsSpatial`.

![The scenario's System tab, Spatial Multiprocessing page: System marked 20, Spatial Multiprocessing 21, and the inherited Tiling raster Build-Tiles.tif marked 22](images/fig-5.10.png)

*Figure 5.10. The Build's tiles as the tiling raster.*

> A tile is a whole number of strata units, so any strata map works for the historical run: it has no transition targets, only the Build's spatial multipliers. Projections are different: a transition target's unit must not be split between tiles, so the tiles must follow the strata level the targets use (section 6). The run waits for its largest tile, and P26's counties range from Plumas to Alpine, so the gain is less than the number of tiles suggests.

*Table 5.1. P26's 17 counties as tiles, largest first: simulation cells (0.09 km² each), area, and share of the study area's 303,756 cells. Counted from the Build's `SecondaryStrata.tif`.*

| County | State | Cells | Area (km²) | Share of cells |
| --- | --- | --: | --: | --: |
| Plumas | CA | 60,081 | 5,407 | 19.8% |
| El Dorado | CA | 39,983 | 3,598 | 13.2% |
| Tuolumne | CA | 31,216 | 2,809 | 10.3% |
| Placer | CA | 30,354 | 2,732 | 10.0% |
| Sierra | CA | 25,398 | 2,286 | 8.4% |
| Nevada | CA | 22,929 | 2,064 | 7.5% |
| Alpine | CA | 19,868 | 1,788 | 6.5% |
| Calaveras | CA | 14,284 | 1,286 | 4.7% |
| Butte | CA | 13,315 | 1,198 | 4.4% |
| Mariposa | CA | 9,906 | 892 | 3.3% |
| Lassen | CA | 8,454 | 761 | 2.8% |
| Amador | CA | 8,039 | 724 | 2.6% |
| Washoe | NV | 6,859 | 617 | 2.3% |
| Yuba | CA | 4,914 | 442 | 1.6% |
| Mono | CA | 4,064 | 366 | 1.3% |
| Douglas | NV | 2,866 | 258 | 0.9% |
| Carson City | NV | 1,226 | 110 | 0.4% |
| **Total** |  | **303,756** | **27,338** | **100%** |

The tiles are very uneven: Plumas has 49 times the cells of Carson City, and the four largest counties hold over half the study area. A run cannot finish before its largest tile, so with county tiles P26 runs at best about five times faster than without tiles (100% / 19.8%), however many cores the computer has. Plumas also sets the memory: its job holds about a fifth of the whole study area's cells, while the five smallest tiles together hold less than a twentieth.

That is why stage 1 makes tiles of about equal size, by grouping the counties or, as in this guide's P26 Build, by cutting grid tiles (section 5.3.1). Equal tiles finish together, and a few equal tiles run as fast as 17 county tiles would while loading each job's fixed memory (below) fewer times.

10. Turn on multiprocessing for the library. Double-click the library in the Explorer (23), open **System > Multiprocessing > General** (24), tick **Enable multiprocessing** (25) and set **Maximum number of jobs** (26). More jobs than tiles leave the extra jobs idle; more jobs than processor cores slow the run. The **Multiprocessing** button on the toolbar is highlighted while it is on (27).

![The library settings, System tab, Multiprocessing General page: the library tab marked 23, General 24, Enable multiprocessing ticked 25, Maximum number of jobs 60 marked 26, and the highlighted Multiprocessing toolbar button 27](images/fig-5.11.png)

*Figure 5.11. Library multiprocessing turned on.*

> Section 1.4 turned library multiprocessing off for the Build. Turn it on for tiled ST-Sim runs, and off again before running a Build.

**Cores, tiles and memory.** Each job is a separate ST-Sim process that holds its tile's maps in memory: state class, age, strata, the transition multipliers, the 14 carbon pools and the maps being written. So a job's memory grows with the number of cells in its tile, and the run needs the memory of every job running at once. A computer can have enough cores for many jobs but not enough RAM to hold them all; jobs then page to disk or fail, and the run can be slower than with fewer jobs. Three things set the balance:

- **Model resolution.** Halving the cell size quadruples the cells, and with them each job's memory. P26 has about 300,000 cells at 300 m; at 30 m it would have about 30 million.
- **Tile size.** Smaller tiles need less memory per job, but only the largest tile sets the peak, and P26's largest counties hold many times the cells of its smallest.
- **Maximum number of jobs.** This is the number of tiles held in memory at once.

A job's memory has two parts: a fixed part that every job loads whatever its size (the project's definitions, strata lists, transition and flow tables), and a part that grows with its tile's cells. To choose the number of jobs, start a tiled run with a few jobs and watch the **SyncroSim.Console** processes in Task Manager (**Details** tab, one per job, with a **Peak working set** column you can add). Then set **Maximum number of jobs** so that the jobs' peaks together fit in the free RAM, leaving a few GB for Windows and Studio, and no more than the number of cores. If a run fills the RAM, lower the jobs or split the study area into more, smaller tiles; smaller tiles lower the part that grows with cells, but not the fixed part.

#### 5.3.1 Grid tiles

Tiles of whole strata units cannot finish before their largest unit. With Land Manager as the secondary strata, Olympic National Park holds 59% of the land, so two tiles are the most that help. Grid tiles ignore the strata: stage 1 cuts the land into rectangles of the model grid that each hold about the same number of land cells.

To use them, on **Build Options** tick **Split runs into tiles** and pick **Grid: blocks of equal land cells** in the list beside it. Leave the number at auto, or type the number of tiles.

- **For the historical run only.** Grid tiles split strata units, and a transition target must not be split between tiles. The historical run has no targets above zero, so any tiles suit it. A projection on a Build with grid tiles does not inherit them: stage 9 gives it whole Secondary units, or the tiles of its Run Settings, and says so in its log.
- **Sized in cells, not km.** A job's time and memory follow the number of cells in its tile, so the same number of tiles suits a 30 m and a 150 m model with the same number of cells. Stage 1 logs the cells in a tile and what that is in km² at the model's cell size.
- **Automatic.** The number of tiles is the square root of the land cells in thousands, capped by the processor cores: 17 tiles for 275,000 cells, 32 for a million, 71 for five million. A study area under 20,000 cells runs as one job.

*Table 5.2. Grid tiles timed on the first five years of an Olympic National Park and Forest historical run: 150 m, 275,745 land cells, a 112-core server. Times are minutes:seconds.*

| Tiles | Land cells per tile | Running the jobs | Merging the tiles | Total | Times faster |
| --: | --: | --: | --: | --: | --: |
| 1 | 275,700 | 15:24 | 0:02 | 15:32 | 1.0 |
| 2 | 138,000 | 8:12 | 0:14 | 8:32 | 1.8 |
| 4 | 69,000 | 5:19 | 0:19 | 5:46 | 2.7 |
| 8 | 34,500 | 3:12 | 0:30 | 3:52 | 4.0 |
| 16 | 17,200 | 2:02 | 0:46 | 3:01 | 5.1 |
| 32 | 8,600 | 1:44 | 1:20 | 3:27 | 4.5 |
| 60 | 4,600 | 2:12 | 2:42 | 5:36 | 2.8 |
| 100 | 2,800 | 3:34 | 3:56 | 8:39 | 1.8 |

What the timings show:

- **More tiles stop helping early.** Every job costs about 17 seconds for each simulated year whatever the size of its tile, plus about 0.6 seconds for each 1,000 cells. Below about 10,000 cells a tile, smaller tiles save almost nothing. The best here was 16 tiles, 5.1 times faster than one job, on a computer with 112 cores.
- **Merging costs more with every tile.** It took 46 seconds at 16 tiles and 3 minutes 56 seconds at 100, longer than running the 100 jobs. The automatic number is where a smaller tile's saving and one more tile's merge balance.
- **More tiles than cores is slower.** Each waiting job pays its fixed cost again.
- **Equal cells beat equal areas.** A run lasts as long as its largest tile, and a full square of a fixed size holds more cells than an equal share of the land.
- **More merge threads shorten the merge.** With 17 tiles over 10 years the merge took 2:29 on 1 thread, 1:49 on 2, 0:57 on 8 and 0:50 on 16; more than that added nothing. A new library starts with 8, where SyncroSim's own default is 2. The number is in the library's properties, System > Multiprocessing > Spatial: Number of threads to use when merging tiles. On a computer short of memory a lower number may be faster.

The whole historical run, 39 years on 17 tiles, took 21:30: 13:52 running the jobs and 7:24 merging the tiles.

These are one model on one computer. A model with more cells gains more from tiles, since the fixed cost is a smaller share of each job.

### 5.4 Run the historical run

11. Save the library (**File > Save**) and run the scenario as in section 4.1. Its result appears in the scenario's **Results** folder.

With spatial multiprocessing on, the Run Monitor lists the jobs under the scenario (28), each with its own progress bar and the iteration and year it has reached. A run of one iteration has one job per tile. With more iterations, each tile's iterations are shared among several jobs, up to the library's **Maximum number of jobs**: P26's 17 tiles and 11 iterations ran as 60 jobs, three or four for each tile (Job-1 is tile 1, iterations 1 to 3).

![The Run Monitor during the P26 historical run: the P26 - Historical row, result 11, Running, and below it the jobs, marked 28: Job-1 to Job-4 are tile (mask) 1 with iterations 1-3, 4-6, 7-9 and 10-11, then the same for tiles 2 to 5, all simulating 1986-2023 and at timestep 1988](images/fig-5.12.png)

*Figure 5.12. The historical run split into jobs by tile and iteration.*

> The tiles hold about the same number of cells, so the jobs keep pace: all were at 1988 in Figure 5.12. With one tile per county they would not: a small county reaches 1995 while a large one is still at 1987. The scenario finishes when its slowest job does, and then merges the jobs' outputs into one result ("ST-Sim merging jobs" in the run log).

**The P26 run.** Eleven iterations, 1985 to 2023 at 300 m, as 60 jobs at once (17 grid tiles, three or four jobs for each), on the 112-core server (11 December 2026):

| Step in the run log | Time |
| --- | --: |
| ST-Sim creating jobs | 0:01:07 |
| ST-Sim running jobs | 1:01:15 |
| ST-Sim merging jobs | 0:39:19 |
| **Total** | **1:41:48** |

Each job holds one tile, about a seventeenth of the cells, for two to four of the iterations, so the 60 jobs ran side by side for the hour. Merging their tables and maps took another 39 minutes: every iteration's maps are copied into the result, so the merge is the part of a run that grows most with the number of iterations. The result holds the yearly state class, transition, stock and flow tables and, for each iteration, a state class map and a stand age map for every year, a transition map for every year of each mapped family, and a stock map for every year of each stock group, with yearly average stock and flow maps over the iterations: 24,432 files, 8.2 GB in the library's data folder, 5.9 GB of it the stock maps of the iterations.

### 5.5 Checking the run

A historical run should reproduce the history the Build mapped. Three checks are worth making on every new study area.

**Transitions against the record.** Compare each family's simulated area per year (the run's Transitions chart, or the Run Figures of section 5.6) with the Build's **Historical Transition Summary** (Build Results). Each family should come close over the whole record. In P26 over 1986-2023, as the mean of the 11 iterations, urbanization (245 km² against 245), intensification (99 against 99) and agricultural expansion (2 against 2) matched the record, fire came within 0.2% (12,412 km² against 12,430), drought and insect mortality within 3% (205 km² against 210), and harvest was 9% short (2,188 km² against 2,392). The harvest shortfall is cuts the model cannot place (one transition per cell per year, classes without a harvest pathway) and cuts the minimum harvest ages (section 3.6) keep out of stands that regrew too little after an earlier clearcut.

**Developed land.** The run should end with about the developed area the Build mapped for the last year. In P26 the run went from 876 to 1,120 km² developed over 1985-2023; the Build's Area-matched maps hold 1,121 km² in 2023, and NLCD at 30 m 1,108 km². This holds for Area-matched state classes (section 3.3.1). With Modal state classes, a cell that is only partly developed (a road through forest) switches between developed and forest from year to year; the model has no pathway from developed land back to forest, so such a run urbanizes less than the record shows yet ends with more developed land. For the same reason, the Projection Setup (stage 9) counts only first-time gains when it sets projection rates (section 6).

**Carbon.** Total ecosystem carbon should change smoothly except in large disturbance years. In P26, as the mean of the 11 iterations, it rose from 504.7 Tg C in 1985 to 533.7 Tg C in 2019, then lost 12.2 and 16.2 Tg C in the fire years 2020 and 2021, ending at 504.6 Tg C in 2023, about where it began: fire emissions, while much of the burned forest's live carbon moved into standing dead wood, which then decays over the following decades. Each iteration runs on its own FIA draw (section 5.1), so the iterations start apart, between 499.4 and 509.8 Tg C, and end between 497.2 and 507.2 Tg C.

### 5.6 Run Figures (stage 13)

Stage 13 draws report figures of a run in the same format as the Build figures (section 4.5): up to about twenty PNGs with a *Figure N* header, lettered panels, and maps on shaded relief. It works for historical runs and projections.

| Figure | Shows |
| --- | --- |
| Land cover change | (a, b) land cover and land use in the first and last year, under one legend; (c) the change between them: land-use change, forest harvested at least once (clearcut, salvage or selection), and other changes of class put down to fire, drought and insect mortality, or other change |
| Fire | (a) times burned; (b) highest burn severity; (c) year of the last fire, in 5-year classes |
| Forest harvest | (a) times harvested; (b) most intensive harvest type; (c) year of the last harvest, in 5-year classes |
| Total ecosystem carbon | (a, b) carbon in the first and last year; (c) the change, loss in brown and gain in green |
| Live carbon | the same maps as Total ecosystem carbon, for live biomass alone |
| Spread of carbon over the iterations (added after lucasCore 2.6.0) | for a run of several iterations: (a) how much each cell's total ecosystem carbon in the last year differs over the iterations (the highest less the lowest, or the 95th less the 5th percentile of 20 iterations or more); (b) the same as a share of the cell's mean; (c, d) the same for live carbon. The spread comes from chance (where fire, harvest and the other transitions fall) and, on a Build with draws, from each iteration's own growth and carbon values. It needs the stock maps of every iteration, which a run on a Build made with lucasCore 2.6.0 or later writes |
| Land area by cover group | (a) area of each cover group per year; (b) change since the first year |
| Transitions per year | each family's area per year in the run (bars) against the Build's record (points) |
| Carbon stocks | (a) carbon by pool per year; (b) the net ecosystem carbon balance |
| Carbon fluxes | (a) net primary productivity, heterotrophic respiration and net ecosystem productivity; (b) carbon lost each year by cause, and net biome productivity; (c) carbon emitted to the atmosphere, by driver; (d) carbon carried off the land as wood, crops and by water; (e) the mean carbon balance; (f) net biome productivity by land cover; and, where there is drought and insect mortality, (g) live carbon killed and left on the land, by cause |
| Carbon by secondary stratum | (a) change in carbon density; (b) total carbon in the last year, by county; with several iterations, whiskers for the lowest and highest |
| Wetland methane | (a) methane per year by wetland type: palustrine emergent, estuarine emergent and forested; (b) net biome productivity as CO2, and with methane at its CO2 equivalent. Drawn when the run's wetlands released methane |
| Probability of change | for a run of several iterations: the share of the iterations in which each cell burned, had a drought and insect mortality event or was harvested at least once, and in which it is developed in the last year where it was not at the start |
| After disturbance, and reforestation | (a) how each cell that was in a disturbed class left it, or that it is still waiting; (b) what put it there: stand-replacing fire, drought and insect mortality, or both; (c) the year of the last of those events; and the year natural non-forest became forest. Iteration 1, from the yearly transition maps |
| Disturbed land and reforestation over time | (a) area in the disturbed classes each year; (b) area entering them, by cause; (c) area leaving them, back to their type or converted, and the area that reforested |
| Carbon against the carrying capacity (a chart and a map) | the run's live biomass, dead wood and litter against the capacity the Build mapped, per year and as a share; maps of the capacity, the stock of the last year and the difference (section 7.6) |
| Harvested wood products | (a) carbon stored in products in use and in landfills; (b) net biome productivity with the change in that store added. Drawn when a Wood Products result exists for the run (section 7.5) |

Each figure is drawn only when the run wrote what it needs: the land cover figure needs the run's state class maps, the fire figure its Fire transition maps, the harvest figure and the change map's harvest classes its clearcut and selection type group maps (section 5.2), and the carbon maps its Total Ecosystem average stock maps (all on by default in sections 5.2 and the Build's stock-flow output).

Two stand age figures follow the disturbance figures. **Forest stand age** maps the age of the forest cells in the first and last year of the run. **Forest by stand age** charts (a) the share of the forest in each age class in those two years and (b) the median stand age of all forest and of the ten most extensive forest types. They need the run's stand age maps of the first and last year; cells in a disturbed class are left out.

1. Right-click the **Figures** folder (section 4.5), choose **New > Scenario** and name it (29), for example `Historical Run Figures`.
2. Add the **Build result** as its dependency, as in section 4.5, not the run. The Build result supplies the grid, the strata, the state class colours and the historical record. The run is chosen in step 4. The new scenario is marked (30) in Figure 5.14.
3. On **General > Pipeline** (31), untick **Inherit values**, choose **No Data**, and add **13 - Run Figures** as the only stage, with Run Order 1 (32).

![The Historical Run Figures scenario open, its tab \[12\] marked 29; the General tab with Pipeline marked 31 and the single stage 13 - Run Figures at Run Order 1 marked 32](images/fig-5.13.png)

*Figure 5.13. The Run Figures scenario and its pipeline: stage 13 alone.*

4. On the **LUCAS Core (model builder)** tab, open **Figures and Analysis > Run Figures** (33) and pick the run from the **Run to draw** drop-down (34). It lists this project's historical runs and projections, newest first, with their result Ids. For the historical run figures, pick `[11] P26 - Historical`. Leave it at **(the newest run)** to draw the newest run in the library.
5. Save the library and run the scenario. It took 6 minutes for P26's 11 iterations; a run of one iteration takes about a minute.
6. Open the result: the figures are under **LUCAS Core > Figures and Analysis > Figures > Run Figures (PNG)**, in the figure viewer (section 8.1). The files are in the library's data folder, under `<library>.ssim.data\Scenario-<result id>\lucasCore_OutputRunFigure`.

![The Explorer with \[12\] Historical Run Figures in the Figures folder, marked 30; the LUCAS Core (model builder) tab with Run Figures marked 33; the Run to draw drop-down set to \[11\] P26 - Historical, marked 34, with a note below it](images/fig-5.14.png)

*Figure 5.14. The Run Figures scenario and the run to draw, picked from the drop-down (here the historical run, result 11).*

7. To save them all to a folder, select the result scenario in the Explorer. In the panel below the Explorer, open the **Export** tab (35), select **LUCAS Core > Run Figures (PNG)** (36) and click **Open** (37), then choose the folder to copy the PNGs into, as in section 4.5.

![The Export tab below the Explorer, marked 35, with LUCAS Core (model builder) > LUCAS Core > Run Figures (PNG) selected and marked 36, and the Open button marked 37](images/fig-5.15.png)

*Figure 5.15. Exporting the run figures to a folder.*

**Examples from the P26 historical run.** Four of the 18 figures stage 13 drew for the P26 historical run (result 11, 1985 to 2023, 11 iterations). For a run of several iterations the charts show the mean and the range of the iterations, and the maps show iteration 1:

![Run Figure 1 of P26: state class maps for 1985 and 2023 side by side under one legend, and a change map that shows fire in red across the north and centre, harvest in brown and gold across the forest and urbanization in pink around the towns: urbanized 244 km², harvested 1,996 km²](images/fig-5.16.png)

*Figure 5.16. Land cover change: (a, b) state class in 1985 and 2023; (c) the change between them. Iteration 1 urbanized 244 km² and harvested 1,996 km² of forest.*

![Run Figure 9 of P26: total ecosystem carbon density maps for 1985 (506.4 Tg C) and 2023 (504.8 Tg C, the mean of 11 iterations), and a change map with losses in brown where the large fires burned and gains in green across most of the remaining forest, -1.6 Tg C](images/fig-5.17.png)

*Figure 5.17. Total ecosystem carbon: (a, b) carbon density in 1985 and 2023 (506.4 and 504.8 Tg C); (c) the change, -1.6 Tg C. Losses follow the large fires of the north and centre; most of the remaining forest gained carbon.*

![Run Figure 16 of P26, seven panels: (a) lines of net primary productivity, heterotrophic respiration and net ecosystem productivity per year; (b) bars of losses by cause, largest for fire in 2020 and 2021, and a line of net biome productivity, mean -0.004 Tg C a year; (c) emissions to the atmosphere by driver; (d) carbon carried off the land; (e) the mean carbon balance as a waterfall; (f) net biome productivity by land cover; (g) live carbon killed and left on the land](images/fig-5.18.png)

*Figure 5.18. Carbon fluxes: (a) net primary productivity, heterotrophic respiration and net ecosystem productivity; (b) losses by cause and net biome productivity, a mean of 0.00 Tg C per year; (c) emissions by driver; (d) carbon carried off the land; (e) the mean carbon balance; (f) net biome productivity by land cover; (g) live carbon killed and left on the land. Fire emissions in 2020 and 2021 turned the study area into a carbon source and cancelled the gains of the earlier years.*

The run's **Transitions per year** figure compares each family with the Build's Historical Transition Summary, which the stage reads from its dependency. With the run result as the dependency instead of the Build result, the figure shows the run's bars alone.

![Run Figure 12 of P26: eight bar charts, one per transition family, of the area simulated per year with the Build's recorded area as a point: urbanization 245 against 245 km², intensification 99 against 99, ag expansion 2 against 2, ag contraction 11 against 10, ag change 0 against 0, fire 12,412 against 12,430, forest harvest 2,188 against 2,392 and drought and insect mortality 205 against 210](images/fig-5.19.png)

*Figure 5.19. Transitions per year: each family's simulated area (bars, the mean of the iterations, with a line for their range) against the Build's historical record (points), with the 1986-2023 totals in each panel title. Urbanization, intensification, agriculture, fire and drought and insect mortality follow the record year by year; harvest falls short in most years (9% over the run; section 5.5).*

## 6. The Projection Setup

The Projection Setup prepares everything a projection needs, once, so that any number of projections can then run on it as ST-Sim alone (chapter 7). It is a preparation scenario with two stages:

- **9 - Projection Transitions** sets how much of each transition happens in each unit and projection year, by drawing whole historical years from the Build's record. It also makes the **hand-over**: the historical run's final state class, age and stock maps become the projection's starting conditions.
- **10 - Transition Suitability** sets where the transitions go: a suitability surface for each land-use group, fitted on the annual NLCD record, and the historical patch sizes.

A Projection Setup is made once per historical run it starts from and per set of projection rules. It depends on the Build result, and names the historical run on its Run Settings page (section 6.2).

This chapter walks through Run Settings, Land Use Change, Spatial Allocation, Fire and Mortality. Stages 9 and 10 also read three more pages of the Projection group, **Fuel Treatments**, **Forest Management** and **Post-Disturbance Recovery**, and the Build's **Natural Change** page (section 3.3.6). Each carries its own notes on the page; this guide does not walk through those three yet.

> The hand-over needs the historical run's state class, age and stock maps for its last year (2023 for P26). A historical run writes them by default; if age maps were switched off, tick **Ages** on the run's Spatial output page and run it again (section 5.2).

### 6.1 Create the Projection Setup scenario

1. Right-click **Definitions**, choose **New > Folder** and name it `Projection Setup`, as for the Figures folder (section 4.5). Right-click the folder, choose **New > Scenario** and name it (1), for example `P26 - Projection Setup`.
2. Add the **Build result** as its dependency (2), as for the historical run (section 5.1). Do not add the historical run: the setup reads its maps from the library, from the run you pick in section 6.2.
3. On **General > Pipeline** (3), untick **Inherit values**, choose **No Data**, and add **9 - Projection Transitions** with Run Order 1 and **10 - Transition Suitability** with Run Order 2 (4).

![The Projection Setup folder in the Explorer with \[14\] P26 - Projection Setup marked 1 and its dependency, the Build result \[6\] P26 - Build, marked 2; the General tab with Pipeline marked 3 and the stages 9 - Projection Transitions and 10 - Transition Suitability at Run Order 1 and 2 marked 4](images/fig-6.1.png)

*Figure 6.1. The Projection Setup scenario: the Build result as its dependency and stages 9 and 10 as its pipeline.*

### 6.2 Run Settings

Run Settings sets the projection years, where the projection starts, the Monte Carlo iterations and the spatial tiles.

4. On the **LUCAS Core (model builder)** tab, open **Projection > Run Settings** (5).
5. **End year** (6): the last projection year; blank runs to 2100. Projections start the year after the Build's historical end (2024 for P26). The P26 example runs to `2050`.
6. **How the projection starts** (7): choose **Stand-alone** and pick the historical run from the list: the result scenario of chapter 5 (`[11] P26 - Historical` for P26). Stage 9 copies that run's 2023 state class, age and carbon stock maps into the setup as the projection's starting conditions, so the history is run once and every projection shares it. (**Continuous** is for a projection that runs the historical years itself in the same run; it is rarely needed.)

   With more than one iteration, iteration 1 of the projection starts from iteration 1 of the historical run, iteration 2 from iteration 2, and so on (state class, age and stocks), so the historical run needs at least as many iterations as the projection. Nothing has to be set for this: every run on a Build keeps the stock maps of every iteration, every year, for the 16 stock types a run starts from. If those maps were switched off in the historical run, every iteration starts from the same maps instead: the first iteration's state class and age, and the stocks averaged over the iterations. Stage 9's log says which it used.
7. **Historical years drawn**: leave **All historical transition years** ticked, or give a shorter reference period (for example `2001` to `2023`). Each projection year draws one whole historical year from this period; groups in the same sampling set draw the same year, so a year's land use keeps its real mix. The next group, Transition targets, has one choice, Target areas from. Blank takes each Target group's area in a drawn year from the historical maps. Pick the historical run on this Build to take what that run realized in the year, unit by unit, so that the projection continues at the rate the model could reproduce (the maps also hold change the model cannot place).
8. **Iterations** and **Random seed** (8): each iteration draws its own sequence of historical years, and the same seed gives the same draws. Give the number of iterations the projections will run: stage 9 writes the targets, rates and starting maps for exactly this many, so a projection on this setup cannot run more. P26 uses `11`, the same as its historical run: iterations 1 to 10 carry the ten growth draws, and iteration 11 the package's own tables, the base case (section 3.7).
9. **Transition types within a named group**: leave **Weight each type by its historical share**, so urbanization keeps the historical mix of open, low, medium and high intensity.
10. **Spatial multiprocessing** (9): the box is already ticked, with **auto** tiles of whole **Secondary: Counties** units. The Build's own tiles are a grid, which suits the historical run; a projection has targets, so it is tiled by whole units instead. Auto takes the most tiles that help, 5 for P26 (below). Give a number or another level only to tile this projection differently; untick the box for one job.

![Run Settings: Run Settings marked 5; End year 2050 marked 6; Stand-alone with the historical run \[11\] P26 - Historical marked 7; Iterations 11 and Random seed 1 marked 8; Split the landscape into tiles, auto, of whole Secondary: Counties units marked 9](images/fig-6.2.png)

*Figure 6.2. Run Settings for the P26 Projection Setup.*

**What the tiles do.** Tiles let one projection run in pieces at the same time, one ST-Sim job per tile, joined when they finish. When the setup runs, stage 9:

- **Packs whole units into N tiles.** It takes the counties from largest to smallest and puts each into the tile that is smallest so far. A county is never split, and the tiles come out roughly equal in area.
- **Writes the tile map into the setup's result** (System > Spatial Multiprocessing). Every projection that depends on the setup inherits it and is tiled with nothing to browse to; for the historical run you set this map by hand (section 5.3).
- **Sets every Target group's Target Strata to the tile level.** A transition target is an area per unit and year, and it adds up only when each unit lies wholly inside one tile, so tiles and targets must use the same strata level. Probability groups, such as fire, are exempt.

A run waits for its largest tile, so the speed-up is set by the largest tile, not the number of tiles. P26's largest county, Plumas, holds 19.8% of the cells (Table 5.1), so no tile can be smaller than that:

| Tiles (N) | Largest tile | Speed-up | Packing |
| --- | --- | --- | --- |
| 2 | 50% | 2.0× | two halves |
| 4 | 25% | 4.0× | four tiles of about a quarter each |
| 5 | 20% | 5.0× | five tiles of about a fifth each, Plumas nearly filling one |
| 6 to 17 | 19.8% (Plumas alone) | 5.1× | more jobs, no faster |

*Table 6.1. P26's counties packed into N tiles, by share of the study area's cells; the speed-up assumes a job's time grows with its cells.*

Five tiles are enough for P26, and it is what **auto** chooses: more add jobs, memory and merging time without finishing sooner. Stage 9's log gives the count, the largest tile's share of the land and the memory a tile's job needs.

> Tiles split each iteration, so a projection runs tiles × iterations jobs (5 tiles × 11 iterations = 55 for P26). Library multiprocessing must be on with that many jobs allowed, and the memory guidance of section 5.3 applies: stage 9 estimates about 2 GB for a P26 tile's job. Choosing the tile level here also changes the Target Strata on the Land Use Change page (section 6.3).

### 6.3 Land Use Change

The Land Use Change page sets how much land changes in a projection, and where. It shows a card for each kind of change: urbanization, intensification, agricultural expansion, agricultural contraction, cropland and pasture exchange, and forest harvest. The two tables of rules behind the cards, how much (stage 9) and where (stage 10), open with Show tables. Everything starts at the package defaults, which P26 uses unchanged. Fire's rule is set on the Fire page (section 6.5) and reforestation's on Natural Change (section 3.3.6); the tables list both.

**The cards.** Open **Projection > Land Use Change** (10). Each card has a **How much** choice (12):

- **Same as the reference period** (the default) repeats the area of the drawn historical year.
- **High years** and **Low years** make each unit change at the pace of its highest or lowest third of reference years, every year.
- **Custom multipliers** takes numbers you enter by unit and year: 1 is the reference-period rate, 2 doubles it.
- Urbanization can also follow the **RPA 2020 Assessment**, **ICLUS v2.1.1 (EPA)** or **Population growth (SSP)**, and forest harvest the RPA forest products projection. These need their files in Data Sources.
- Intensification stays at the reference rate or **Follows urbanization**. Cropland and pasture exchange has a balance that shifts it toward cropland (more intensive) or pasture (less intensive).

**Highest multiplier allowed** (11; blank = 3) caps every multiplier except custom ones. Each card's **Where and how** line (13) says in words what the tables hold for it: the units its area is set for, the draw it shares, the protected land it stays off, and how its cells are placed. The small chart on the right of a card shows its multiplier over the projection years; once the setup has run, each card shows the multipliers its result used, and Projection Results > Land Use Multipliers Applied lists them.

![The Land Use Change page: Land Use Change marked 10; Highest multiplier allowed, blank, marked 11; the Urbanization card's How much choice, Same as the reference period, marked 12, and its Where and how line marked 13; below it the Intensification, Agricultural expansion and Agricultural contraction cards, each with the same choice and a chart of a multiplier of 1](images/fig-6.3.png)

*Figure 6.3. Land Use Change: a card for each kind of change, all at the reference-period rate for P26.*

**The tables.** The two tables of rules sit below the last card.

11. Scroll to the bottom of the page and tick **Show tables** (14).
12. **How much changes each year** (15): one row per transition group.
    - **Method**: *Target* gives the group the area it had in the drawn historical year, per unit of the **Target Strata** (here Secondary, the counties); *Probability* gives it the burned or changed fraction of each **Rate Unit** (here pyromes) as a map; *None* turns it off after the historical end.
    - **Sampling Set**: groups with the same name draw the same historical year, so a year's land use, harvest and fire each keep their real mix. The defaults give land use, harvest and fire a set each.
    - **Excluded GAP**: protected-area status codes where the transition may not happen (`1|2|3` keeps urbanization and agricultural expansion off GAP 1-3 land).
13. **Where it goes** (16): one row per group, or per member type, to place. **Fitted** builds a suitability surface by regression on the historical record (fitting settings on the Spatial Allocation page, section 6.4); rows with the same **Surface** share one surface. **Source** and **Event Classes** define a historical event (the NLCD class a cell had the year before, and the class it changed to, or an LCMS tree-removal code for harvest). **Adjacency** makes a cell more likely next to developed land (or agriculture, for agricultural events), updated during the run. **Size Distribution** places patches of the historical sizes. The table scrolls: the urbanization rows are below the harvest rows.
14. **Reset to defaults** (17) restores both tables from the package defaults.

![The bottom of the Land Use Change page: Show tables ticked, marked 14; the stage 9 table marked 15, with the Ag Change, Ag Contraction, Ag Expansion, Forest Harvest and Intensification rows as Target on Secondary strata and Fire as Probability on Pyromes; the stage 10 table marked 16, with Adjacency and Fitted rows; and Reset to defaults marked 17](images/fig-6.4.png)

*Figure 6.4. The tables behind the cards: how much changes each year (stage 9) and where it goes (stage 10).*

*Table 6.2. The default projection rules (defaults/projection/transitions.csv and allocation.csv).*

| Group | How much (stage 9) | Sampling set | Not on GAP | Where (stage 10) |
| --- | --- | --- | --- | --- |
| Urbanization | Target, counties; one area for all four types | Land use | 1-3 | Fitted: one surface for Low, Medium and High (NLCD 22-24), one for Open Space (21); adjacency on |
| Intensification | Target, counties | Land use | - | Random among developed cells |
| Ag Expansion | Target, counties | Land use | 1-3 | Fitted: natural classes to NLCD 81-82; adjacency on |
| Ag Contraction | Target, counties | Land use | - | Fitted: NLCD 81-82 to natural classes |
| Forest clearcut | Target, counties | Harvest | 1-2 | Fitted: forest with LCMS stand-replacing removal |
| Forest selection | Target, counties | Harvest | 1-2 | Fitted: forest with LCMS partial removal |
| Ag Change: cropland to pasture, pasture to cropland | Target, counties; each direction its own area | Land use | - | Adjacency alone: next to the class the cell becomes (NLCD 82 to pasture, 81 to cropland) |
| Reforestation | Target, counties | Reforestation: its own set, drawn from the last 10 reference years (Natural Change) | - | Fitted: barren, shrub, grass and emergent wetland (NLCD 31, 52, 71, 95) becoming forest |
| Fire | Probability, pyromes; one rate map per severity | Fire | - | The rate maps themselves (fire methods: section 6.5) |

With spatial tiles on (section 6.2), the Target Strata of every Target row follow the tile level; here both are the counties. A group with no row in the lower table is placed at random within its units.

> **Drought and insect mortality** has no row here: the Projection > Mortality page alone sets it (section 6.5).

### 6.4 Spatial Allocation

The Spatial Allocation page sets how stage 10 fits the suitability surfaces of the **Fitted** rows on the Land Use Change page. Each surface is a logistic regression of where the historical events happened, against covariates such as distance to developed land and slope. Every box starts blank, which takes the default named beside it; P26 leaves them all blank.

15. Open **Projection > Spatial Allocation** (18).
16. **Settings for** (19): **Every surface**, or one surface (Urbanization, Open Space, Ag Expansion, Ag Contraction, the two Ag Change surfaces, Clearcut, Selection, Reforestation) to give it settings of its own.
17. **Fit the regression on** (20): the region the surfaces are fitted on. The study area is the default. A small study area has few change events, so fit it on a larger region instead (its pyrome, neighbouring counties, or the state) by choosing the kind of unit and adding the units.
18. **Fitting** (21):
    - **Fitting resolution**: blank is 30 m, the grid of NLCD itself, which P26 uses. A coarser resolution (the list offers the model's own cell size among others) fits faster and counts change in larger cells.
    - **Out-of-sample test years**: the last N historical years (11) are held out, the surface is fitted on the earlier years and scored on the later change, then refitted on all years.
    - **Leave out burned pixels**: pixels inside a fire perimeter of the last 3 years are left out, because NLCD relabels burned forest as developed open space for a few years.
    - **Unchanged pixels per year**: the controls sampled against the change events (25,000).
    - **Agriculture flicker window**: an agricultural event that undoes a change of the last 5 years is NLCD flicker, not change, and is dropped.
    - **Place patches**: the historical events of each year are joined into patches, and their sizes in model cells become ST-Sim size distributions, so the model places patches rather than scattered cells.
19. **Covariates** (22): the covariates every surface uses (distance to developed land, developed share within 1 km, housing density, distance to roads, slope, elevation, land cover, GAP status, county). Choose a surface under **Settings for** to add or drop covariates for it alone; by default the agricultural surfaces add distance to agriculture, agriculture share within 1 km and crop productivity (NCCPI), and the harvest surfaces add forest owner type. **Add raster** adds a covariate of your own.
20. **Adjacency** (23): for groups with Adjacency ticked on the Land Use Change page, the share of developed land (or agriculture) within the neighbourhood radius (blank = 3 model cells) raises a cell's suitability, recomputed every 5 years during the run.

The **Rule weights** table at the bottom applies only to groups whose method is **Rules** (a weight per WUI class and GAP status, multiplied); with the default Fitted surfaces it is not used.

![Spatial Allocation: Spatial Allocation marked 18; Settings for Every surface marked 19; Fit the regression on The study area marked 20; the Fitting settings, all blank, with Place patches ticked, marked 21; the covariates marked 22; the blank adjacency radius and update interval marked 23](images/fig-6.5.png)

*Figure 6.5. Spatial Allocation: the fitting region, fitting settings, covariates and adjacency of the suitability surfaces.*

### 6.5 Fire

The Fire page chooses how projected fire is made. Fire is a Probability group (section 6.3): each projection year burns a share of every pyrome, set by the historical year drawn for the fire sampling set. The **Burned area each year** card at the top of the page (25) holds Fire's row of the rules: its method, rate unit and sampling set.

21. Open **Projection > Fire** (24).
22. **Fire method** (26). **Fire group** shows (Fire), the default: the Fire transition group. Choose one of three methods:
    - **1. Historical rates**: each year burns the drawn historical year's share of each pyrome, with that year's own mix of low, medium and high severity. With **Slope selectivity**, a cell's fire probability is scaled by how much more (or less) its slope burned in the historical record, rescaled so the pyrome's burned area holds.
    - **2. Burn probability** (P26): as method 1, but a burn-probability map guides where fire spreads and starts. It already holds terrain and fuels, so it replaces slope selectivity.
    - **3. lucasFireC2F seasons**: each year takes a whole fire season simulated by a lucasFireC2F run (perimeters and severity), drawn per projection year and iteration.

    Methods 1 and 2 size the fires from the interagency fire perimeters, as an ST-Sim size distribution from the first projection year.
23. **Method 2: burn probability** (27). Leave **Burn probability raster** blank to use the Data Sources burn probability (FSim CONUS, LF2020, 270 m), or browse to another (a Wildfire Risk to Communities or lucasFireC2F burn probability). **Ignitions from**: the burn probability itself (default), or the FPA-FOD ignition density, the recorded fire origins smoothed with a Gaussian of the **Ignition smoothing** width (blank = 5,000 m).

Method 3 needs a finished lucasFireC2F run: its library and the result scenario whose per-burn effects table it uses.

**Fire years** (28). Methods 1 and 2 draw a historical fire year for every projection year and iteration. **As this setup draws them**, the default, draws at random, with no regard to the projection's climate. **From the Projection Climate result** lets a Projection Climate scenario pick each year's fire year by the climate of that projection year (section 7.3.2). The setup still places the fire and sizes the fires as above, and serves any number of climate futures. Method 3 keeps its own seasons. P26 takes its fire years from the Projection Climate result, so every projection on this setup needs a Projection Climate result below it (chapter 7).

**Severity patches and high-severity reburns** (29; methods 1 and 2 with fire years **From the Projection Climate result**). Two tick boxes, both ticked for P26, change where each severity falls within the fires. Neither changes how much burns. **Severity patches** makes high, medium and low severity come in patches rather than cell by cell. The setup builds a fixed patch surface from the terrain, each cell's state class and age at the start, and a random field at two scales. It splits that surface within each vegetation type at the type's own mix of high, medium and low severity in the historical fire record, so each type keeps its record mix. **No high severity soon after high severity** stops a cell that burned at high severity from burning at high severity again within **Years without high severity** (blank = 5). The cell can still burn at low or medium severity, and the count starts from the record's last high-severity fire. The setup result's **Fire Severity Patches** table lists the record's mix and how many cells start inside that window (section 6.6). Patches need a record with at least 100 high and 100 medium severity cells. Where fires are nearly all low severity, as in the prescribed and marsh burns of much of the East (Dorchester County, MD: 31 high and 99 medium of 11,340 burned cells), the setup leaves patches off and says why in its run log. The high-severity rule still applies.

In Southern Sierra Nevada (Pyrome 27, 2024-2033), high severity was 14% of the burned area with method 2 and 16% with method 1, against 16% in the record, and each main forest type stayed near its own record share. High-severity patches were more than 20 times larger than without the option, and burned area stayed within 2%.

![Fire: Fire marked 24; the Burned area each year card, a rate map of each pyrome on the Fire draw, marked 25; the Fire group (Fire) and the three methods with 2. Burn probability chosen, marked 26; the Method 2 settings, a blank Burn probability raster and ignitions from the burn probability, marked 27](images/fig-6.6.png)

*Figure 6.6. Fire: method 2, burn probability, with the Data Sources FSim map and ignitions from the burn probability.*

![The lower part of the Fire page: Fire years and climate with From the Projection Climate result chosen, marked 28; Severity patches and No high severity soon after a high-severity fire both ticked, with Years without high severity blank, marked 29](images/fig-6.7.png)

*Figure 6.7. Fire years taken from the Projection Climate result, with severity patches and the high-severity rule on.*

**Mortality.** **Projection > Mortality** (30) sets drought and insect mortality after the historical end; section 3.9 describes the event and every choice on the page. P26 keeps **Historical rates** (31), blocks of 5 years drawn together and **Clustered** placement with every covariate. Under **Timing and amount** it takes **From the Projection Climate result** (32): the setup still draws the blocks of years, and a Projection Climate scenario on this setup then places the more severe blocks in the dry periods of its climate, and can raise the rate in them. As with the fire years, every projection on this setup then needs a Projection Climate result; without one ST-Sim stops, because the drawn years are missing.

![The Projection Mortality page: Mortality marked 30; Historical rates chosen, marked 31; the years the rates come from, all blank; Where it falls, Clustered, with the six covariates ticked; and Timing and amount, From the Projection Climate result, marked 32](images/fig-6.8.png)

*Figure 6.8. Mortality in the projection: the record's rates, clustered, with timing and amount from the Projection Climate result.*

### 6.6 Run and check the Projection Setup

24. Save the library and run the Projection Setup scenario (section 4.1). Its result appears under the scenario's **Results** folder (33), and the Run Monitor shows its Result Id and status (34). The P26 setup is result `[15]`. The Projection Climate scenarios and projections of chapter 7 depend on this result.

![The Explorer with the Projection Setup folder, its scenario \[14\] and the result \[15\] P26 - Projection Setup under Results, marked 33; the Run Monitor with Result Id 15, status Done and the Run Log link, marked 34](images/fig-6.9.png)

*Figure 6.9. The Projection Setup's result.*

The warning triangle on the result is SyncroSim's note that the lucasCore package does not state the SyncroSim version it was built for; it appears on every lucasCore result and can be ignored.

**Time.** The P26 setup took 24 minutes: 6 for stage 9 and 18 for stage 10 (35, 36), which fitted seven surfaces on the 30 m grid, about 55 million cells. Seven of stage 10's minutes went to building its covariate layers (annual NLCD, distances, housing, crop productivity). It caches them per fitting resolution in the library's data folder (`lucasCore-suitability`), so a rerun at the same resolution is faster.

![The end of the run log: 10 - Transition Suitability Total time 00:18:04 marked 35 and Total simulation time 00:23:53 marked 36](images/fig-6.10.png)

*Figure 6.10. The end of the Projection Setup's run log.*

**Checking the result.** Open the result scenario and the **LUCAS Core > Projection > Projection Results** pages it wrote:

- **Suitability Summary** (37): for each surface, the events and controls it was fitted on, the deviance explained, and the out-of-sample test: the surface is fitted on 1986-2012, mapped from 2012, and scored on the change of 2013-2023 (38). AUC is the chance that a cell that changed scores higher than one that did not (0.5 = random); the top 1% and top 10% shares say how much of the test change fell on the most suitable land. A surface that does no better than random in this test (AUC 0.5 or below) is not used: its transitions are placed at random among the allowed cells, with no covariates or adjacency, and the summary lists it as "Covariates dropped: no better than random out of sample".

![The Suitability Summary of setup result 15: Suitability Summary marked 37 and the Ag Contraction Test AUC row, 0.843, marked 38, among the rows of controls, deviance explained, events, patches and test shares of each surface](images/fig-6.11.png)

*Figure 6.11. Suitability Summary: how well each surface placed the held-out change.*

*Table 6.3. The P26 surfaces, fitted at 30 m and scored on the change of 2013-2023.*

| Surface | Test change (km²) | Test AUC | Change in the top 10% of land |
| --- | --- | --- | --- |
| Urbanization (Developed Low, Medium, High) | 8.2 | 0.87 | 64% |
| Open Space | 43.2 | 0.87 | 61% |
| Clearcut | 174.6 | 0.83 | 55% |
| Selection | 275.9 | 0.72 | 27% |
| Reforestation | 671.7 | 0.72 | 17% |
| Ag Contraction | 2.8 | 0.84 | 43% |
| Ag Expansion | 1.0 | 0.996 | 100% |

Every surface beats random placement. Selection harvest and reforestation are the hardest to place, because both are spread widely over the forest. Agriculture is rare in P26, and Ag Expansion's near-perfect score rests on 1 km² of test change, so it says little.

- **Projection Rates** (39): for each group and unit, the mean, minimum and maximum annual area over the reference years, and the share of the land eligible for it. Fire is a rate per pyrome (40): P26 burned 327 km² a year on average and up to 3,700 km² (2021), the range the projection draws from.

![Projection Rates of setup result 15: Projection Rates marked 39, rows of Ag Contraction, Ag Expansion and Forest Harvest targets per county with mean annual area, minimum, maximum and share of eligible land, and the Fire row for Pyromes 26, probability, mean 326.616 and maximum 3700.435 km2, marked 40](images/fig-6.12.png)

*Figure 6.12. Projection Rates: the historical areas each group draws from, per county or pyrome.*

- **Projection Schedule** (41): the historical year drawn for each iteration, projection year and sampling set (42). In 2024, iteration 1 of the P26 setup harvests like 2014 and develops like 2010. The same random seed gives the same schedule. The Fire and Mortality rows are the setup's own draws; with timing from the Projection Climate result, as here, the Projection Climate scenario makes the final choice (chapter 7).

![Projection Schedule of setup result 15: Projection Schedule marked 41 and the six 2024 rows of iteration 1, Fire 2008, Fire: Drawn Year 2008, Harvest 2014, Land use 2010, Mortality 2005 and Reforestation 2021, marked 42](images/fig-6.13.png)

*Figure 6.13. Projection Schedule: the historical year each projection year draws, per sampling set.*

- **Fire Severity Patches** (43): what the severity patches and the high-severity rule of section 6.5 were built on (44). The P26 record has 138,631 burned cells, 26% of them high and 23% medium severity, and 21,579 cells start the projection within 5 years of a high-severity fire, where high severity is held off.

![Fire Severity Patches of setup result 15: Fire Severity Patches marked 43 and its five rows marked 44: cells in the window at the start 21579, record burned cells 138631, record mix high 0.2635, record mix medium 0.2309, and years without high severity after high severity 5](images/fig-6.14.png)

*Figure 6.14. Fire Severity Patches: the fire record's severity mix and the cells that start inside the high-severity window.*

- **Historical Patch Sizes** (45): the historical events joined into patches and counted by size class in model cells, with whether the group was given an ST-Sim size distribution (46). A group gets one only when a fair share of its patches span several model cells. For P26 none does: on the 300 m grid more than 99% of every group's patches fit in one cell (9 ha), so each group is placed cell by cell. A finer model grid, or a study area with larger clearings, gets distributions.

![Historical Patch Sizes of setup result 15: Historical Patch Sizes marked 45; size classes of 1 to 50 model cells for Ag Change, Ag Contraction, Ag Expansion, the two Forest Harvest types, Reforestation and Urbanization, nearly all patches in the one-cell class, with the Written as a Size Distribution column, No on every row, marked 46](images/fig-6.15.png)

*Figure 6.15. Historical Patch Sizes: the size classes of each group's historical patches, in model cells.*

- **System > Spatial Multiprocessing** (47): stage 9 has filled in the tiling raster, `Projection-Tiles.tif` (48), the five county tiles of section 6.2. Every projection on this result inherits it.

![The result's System tab marked 47, Spatial Multiprocessing page, with the tiling raster Projection-Tiles.tif filled in, marked 48](images/fig-6.16.png)

*Figure 6.16. The tile map stage 9 wrote, inherited by every projection.*

- **Validation** (49): stage 9's and stage 10's checks (50). Every one should read Pass: each draw is a reference year, every iteration has starting maps of its own, every group has a target or rate, the mortality rates, surface and spread return the record's events, the historical run's maps are on the Build's grid, the Target groups use the tile strata, each surface beats random placement (or is placed at random, with the AUC in the check's detail), and every placed group has a multiplier from 2024.

![Validation of setup result 15: Validation marked 49 and its eighteen checks marked 50, all Pass: the seven surfaces' out-of-sample tests with their AUC, every allocated group has a multiplier, every draw is a reference year, every iteration has starting maps, every Probability and Target group has its rates or targets, four mortality checks, the historical run's maps are on the grid (run 11), and the Target groups use the tile level (Secondary)](images/fig-6.17.png)

*Figure 6.17. Validation: every check of stages 9 and 10 passed.*

## 7. Projections

A projection is an ST-Sim run from the historical end year forward. Like the historical run, it runs ST-Sim alone: its dependencies supply every input. The Projection Climate result supplies the climate of the projection years. The Projection Setup result supplies the starting maps, the drawn transition amounts, the suitability surfaces and the tiles. The Build result supplies the pathways, growth, flows and stock-flow settings. This chapter makes two climate futures for P26 (section 7.1), runs a projection on each (section 7.2), and describes what else a climate future can carry (section 7.3).

**What varies between iterations.** Each iteration has its own sequence of drawn historical years for each sampling set, so the amounts of land-use change, harvest, fire (with its severity mix) and mortality differ between iterations. Even with the same amounts, ST-Sim places the change in different cells each iteration, weighted by the suitability surfaces, and fires start and spread differently. Each iteration starts from the same iteration of the historical run (section 6.2) and keeps that iteration's growth curves and climate response, where the Build draws them (section 3.4); iteration 11 is the base case. The climate run is the same in every iteration.

> **The draws are made by the Projection Setup, not the projection.** A projection can run only as many iterations as its setup drew: the P26 setup drew 11 (section 6.2), so the projections here run 11. A projection with more iterations than its setup would have no transition targets in the extra iterations, and a Target group without a target lets every eligible cell transition.

### 7.1 The climate future

Climate enters lucasCore as yearly **flow multipliers**: maps that scale growth and decomposition in each cell. The Build's Climate Options (section 3.4) choose the effects; P26 uses the defaults:

| Multiplier (flow group) | What it scales | Climate effect |
| --- | --- | --- |
| Net Growth Forest: Total | forest growth | tree-ring response to temperature and precipitation |
| Net Growth Non Forest: Total | shrub and grass growth | RAP fit: rangeland production against seasonal rain and temperature |
| Net Growth Wetland: Total | emergent marsh growth | temperature |
| Q10 Fast Flows | decay of the fast dead pools (litter, fine woody debris) | Q10 temperature response |
| Q10 Slow Flows | decay of the slow pools (soil) | Q10 temperature response |
| Q10 Wetland Soil, Flows and CH4 | decay and methane of wetland soils | Q10 temperature response |

*Table 7.1. The climate flow multipliers.*

For 1985-2023 the Build writes them from PRISM (stage 7), one set of maps per year. A **Projection Climate** scenario (stage 11) writes them for the projection years from one LOCA2 climate run: a scenario (SSP), a climate model and a replicate. Each year's multiplier is the LOCA2 run's anomaly against that climate model's own 1991-2020 normal (the delta method). So 1.0 still means the climate the growth curves and decay rates were fitted to, the series joins the PRISM years without a step from model bias, and only the change the climate model projects reaches the carbon.

The same result carries what else follows the climate: the response of growth to rising CO2, sea-level rise, and the fire year and mortality of each projection year when the Projection Setup hands them over, as the P26 setup does (section 6.5). Each climate future is its own small scenario, so one Build and one Projection Setup serve any number of them.

> A projection can also run without a Projection Climate result, at the fitted climate (every multiplier 1.0) and with no CO2 effect. That needs a Projection Setup that draws its own fire years and mortality (section 6.5); a setup that hands them to the Projection Climate result, like P26's, needs one for every projection.

**Make the climate future.**

1. Right-click **Definitions**, choose **New > Folder** and name it `Climate`. Right-click the folder, choose **New > Scenario** and name it after the climate run (1), for example `Climate - ACCESS-CM2 ssp245`.
2. Add two dependencies (2): drag the **Build result** (`[6]`) onto the new scenario, then the **Projection Setup result** (`[15]`). Studio puts each new dependency at the top, so the setup result shows above the Build result. The Build supplies the grid, the historical end year and the climate effects. The setup supplies the starting maps, which this result carries into every projection that lists it on top, and the fire years and mortality it hands over. Stage 11 stops when the setup result is missing or listed below the Build result.

![The Explorer with the Climate folder and the scenario \[16\] Climate - ACCESS-CM2 ssp245 marked 1; its Dependencies folder holds the Projection Setup result \[15\] above the Build result \[6\], marked 2](images/fig-7.1.png)

*Figure 7.1. The Projection Climate scenario and its dependencies: the setup result above the Build result.*

3. On **General > Pipeline** (3), untick **Inherit values**, choose **No Data**, and add **11 - Projection Climate** as the only stage (4).

![The climate scenario's General tab, Pipeline marked 3, with 11 - Projection Climate as the only stage at Run Order 1 marked 4](images/fig-7.2.png)

*Figure 7.2. The Projection Climate pipeline: stage 11 alone.*

4. On the **LUCAS Core (model builder)** tab, open **Projection > Climate** (5) and choose the LOCA2 run (6): the **Scenario (SSP)**, the **Climate model** (the line below the fields lists the SSPs and replicates that model has), and the **Replicate** (the default is the lowest-numbered replicate with that SSP). Set **Last year** to at least the projection's end year (blank = 2100). The P26 example uses SSP2-4.5, ACCESS-CM2, r1i1p1f1, to 2050. **Rescan LOCA2 folder** updates the lists after runs are added to or removed from the LOCA2 folder. The page's CO2 fertilization group (section 7.3.1) is Central unless you change it.

![The Projection > Climate page, Climate marked 5, and the LOCA2 run marked 6: Scenario SSP2-4.5, Climate model ACCESS-CM2, Replicate lowest-numbered (r1i1p1f1), Last year 2050, the line ACCESS-CM2 runs: SSP2-4.5, SSP3-7.0, SSP5-8.5, each r1i1p1f1, and the Rescan LOCA2 folder button; below it the CO2 fertilization group at Central with its table of betas](images/fig-7.3.png)

*Figure 7.3. The LOCA2 run of the climate future.*

> The lists of scenarios, models and replicates are made from the runs in the LOCA2 folder. That is the Data Sources path when it is set, and otherwise the home's `climate/loca2`, which holds the runs the Data Download fetched (section 1.6.4, step 7). After a download adds runs, click **Rescan LOCA2 folder**: runs no longer in the folder are marked "none found in the LOCA2 folder" and drop out of the lists. Stage 11 reads the run from the same folder. If the run is not there, it stops with a clear message that names the models or replicates that do have the chosen SSP.

5. **Projection > Mortality and Climate** (7) acts on the drought and insect mortality a Projection Setup hands over (section 3.9). Its two sliders (8) are off by default: **When** moves the outbreaks the setup drew into the dry periods of this climate run, and **How much** raises the event in dry periods. P26 leaves both off, so outbreaks fall where the setup drew them, at the rates of the record.

![The Mortality and Climate page marked 7, with its two sliders marked 8: When, outbreaks placed in dry periods, at As drawn; and How much, the event raised in dry periods, at No increase](images/fig-7.4.png)

*Figure 7.4. Mortality and Climate: both settings off for P26.*

6. **Projection > Fire and Climate** (9) sets how the fire years are drawn when the setup hands them over (10). Blank is the climate analog draw among the 10 nearest historical years (section 7.3.2), which P26 uses. **Projection > Sea Level** is off unless ticked (section 7.3.3).

![The Fire and Climate page marked 9, with its two rows marked 10: Fire Years, blank = Climate analog draw, and Analog Years, blank = 10, both blank](images/fig-7.5.png)

*Figure 7.5. Fire and Climate: the defaults, a climate analog draw among 10 years.*

7. Save the library and run the scenario. Run Projection Climate scenarios one at a time. The result appears in the Run Monitor (11).

![The Run Monitor with Climate - ACCESS-CM2 ssp245, Result Id 20, status Done, marked 11](images/fig-7.6.png)

*Figure 7.6. The Projection Climate result.*

The P26 result (`[20]`) took 3 minutes and wrote 757 maps (126 MB) for 2024 to 2050, among them the growth maps of the Build's 10 climate response draws. Its run log reports what the climate future does:

- **Flow multipliers**, as means of the first and last projected decade. Under ACCESS-CM2 SSP2-4.5, forest growth is 1.03 in 2024-2033 and 1.05 in 2041-2050, non-forest growth 1.09 and 1.14, and decay of the fast and slow pools rises to 1.23 and 1.16.
- **CO2**: 426 ppm in 2024 to 507 ppm in 2050, which raises forest growth by 3 to 8% in 2050.
- **Fire**: the projected fire seasons average 1.2 standard deviations hotter and drier than 1984-2014, so the analog draw burns 1.7 times the reference mean.
- **Mortality**: the setup's blocks as it drew them.

**A second climate future, by copying the first.** A copy keeps the dependencies, the stage 11 pipeline and every setting, so only the name and the run need changing:

- Select the climate scenario and choose **Copy** (right-click, or Ctrl+C), then select the **Climate** folder and choose **Paste**. The copy is named after the original with `  - Copy ` added.
- Open the copy and, on **General > Summary**, rename it, for example `Climate - ACCESS-CM2 ssp585`.
- On **Projection > Climate**, change the **Scenario (SSP)** (12), here to SSP5-8.5, and keep the climate model, replicate and last year. Save and run.

![The copy's Projection > Climate page with Scenario (SSP) marked 12, set to SSP5-8.5, and ACCESS-CM2, the lowest-numbered replicate and 2050 unchanged](images/fig-7.7.png)

*Figure 7.7. The copy's LOCA2 run, changed to SSP5-8.5.*

The SSP5-8.5 result (`[21]`) has forest growth at 1.04 in the first decade and 1.03 in the last, non-forest growth at 1.06 and 1.12, and decay of the fast and slow pools rising to 1.24 and 1.17. CO2 reaches 563 ppm in 2050 (forest growth 5 to 13% higher), and the analog draw again burns 1.7 times the reference mean.

### 7.2 The projection

8. Right-click **Definitions**, choose **New > Folder** and name it `Projections`. Right-click the folder, choose **New > Scenario** and name it after the climate future (13), for example `P26 - Projection ACCESS-CM2 ssp245`.
9. Add three dependencies (14) that list, from the top: the **Projection Climate result** (`[20]`), the **Projection Setup result** (`[15]`), then the **Build result** (`[6]`). Studio puts each new dependency at the top, so add them in the order Build result, setup result, climate result: the same order as the Projection Climate scenario's (step 2), with the climate result added last.

![The Explorer with the Projections folder and the scenario \[22\] P26 - Projection ACCESS-CM2 ssp245 marked 13; its Dependencies folder holds the climate result \[20\], the Projection Setup result \[15\] and the Build result \[6\], from the top, marked 14](images/fig-7.8.png)

*Figure 7.8. The projection's dependencies: the climate result, the setup result, then the Build result.*

> **Dependency order matters.** For each page, a scenario takes the data of the first dependency that has any, and the next dependency only fills the pages the first lacks. The climate result comes first: it holds the projection years' flow multipliers and CO2 rows, the fire years and mortality drawn for this climate, and the setup's starting maps (the historical run's 2023 maps), with the sea-level transition maps added when Sea Level is on. The setup is next, with the transition targets, the suitability surfaces and projection maps from 2024, and the tiles. The Build is last and fills everything else. With the Build above the setup, the projection would restart from the 1985 landscape with no projection targets.

10. On **General > Pipeline** (15), untick **Inherit values** (the pipeline is otherwise inherited from the climate result: stage 11), choose **No Data**, and add **ST-Sim** as the only stage (16).

![The projection's General tab, Pipeline marked 15, with ST-Sim as the only stage at Run Order 1 marked 16](images/fig-7.9.png)

*Figure 7.9. The projection's pipeline: ST-Sim alone.*

11. On the **ST-Sim** tab, **Run Control** (17): start year `2023` (the historical end), end year `2050` (the setup's end year), **Total iterations** `11` (as many as the setup drew), and tick **Run model spatially** (18).

![The projection's ST-Sim tab, Run Control marked 17, with Start years 2023, End years 2050, Total iterations 11 and Run model spatially ticked, marked 18](images/fig-7.10.png)

*Figure 7.10. Run Control: 2023 to 2050, 11 iterations, spatial.*

12. The outputs need no setting: they come from the Build result, as for the historical run (section 5.2), and show greyed. **Output Options > Spatial** (19) has state classes, ages and transitions every 1 year (20). **Output Options > Tabular** has state classes, transitions and transition attributes every year. **Output Filters > Transition Groups** keeps maps to the main families and the two harvest type groups. If you untick Inherit values on one of these pages, set the same values there.

![The projection's Spatial output page, Spatial marked 19, with State classes, Ages and Transitions every 1 years ticked and greyed, marked 20](images/fig-7.11.png)

*Figure 7.11. Yearly state class, age and transition maps, inherited from the Build result.*

The stock and flow outputs (yearly tables and average stock and flow maps) also come from the Build result, and the tiles from the setup result (section 6.2).

13. **A second projection, by copying the first.** Copy the projection and paste it into the **Projections** folder, as for the climate scenario, and rename it, for example `P26 - Projection ACCESS-CM2 ssp585`. Then change its climate result: right-click the copy's `[20]` dependency and choose **Remove** (this removes the link, not the result), and drag the other climate result (`[21]`) onto the copy. It goes on top.

The P26 example runs two climate futures of one climate model, ACCESS-CM2: a moderate scenario, SSP2-4.5 (`[22]`, 21), and a high-emission scenario, SSP5-8.5 (`[23]`, 23). Each lists its own Projection Climate result above the same setup and Build results (22, 24).

![The Explorer with two projections in the Projections folder: \[22\] P26 - Projection ACCESS-CM2 ssp245 marked 21, with dependencies climate result \[20\], Projection Setup \[15\] and Build \[6\] marked 22; and \[23\] P26 - Projection ACCESS-CM2 ssp585 marked 23, with dependencies climate result \[21\], Projection Setup \[15\] and Build \[6\] marked 24](images/fig-7.12.png)

*Figure 7.12. Two projections on one Projection Setup: SSP2-4.5 and SSP5-8.5, each with its own Projection Climate result on top.*

To compare climate futures, make one Projection Climate scenario per SSP and model, and one projection on each, all on the same Projection Setup result. They share the setup's draws of land use and harvest, so the differences between them are the climate's: growth, decay and, with fire years from the climate result, the area burned.

**Running the projections side by side.** Projections are ST-Sim-only scenarios, so SyncroSim can run several at once, and each still splits into its tiles and iterations.

14. Double-click the library in the Explorer, open **System > Multiprocessing > General** (25), and tick **Run multiple scenarios in parallel** (26), with **Enable multiprocessing** on and a **Maximum number of jobs** (27) that covers every scenario: 5 tiles × 11 iterations × 2 projections = 110 jobs for P26.

![The library's System tab, Multiprocessing General page: General marked 25, Run multiple scenarios in parallel ticked, marked 26, below Enable multiprocessing, and Maximum number of jobs 110 marked 27](images/fig-7.13.png)

*Figure 7.13. Library multiprocessing set to run several scenarios at once.*

15. Save, select the projections in the Explorer (28: Ctrl-click or Shift-click) and click **Run** in the toolbar (29), or right-click and choose **Run**.

![The Explorer with the two projections, 22 ssp245 and 23 ssp585, both selected and marked 28, and the Run button of the toolbar marked 29](images/fig-7.14.png)

*Figure 7.14. Running the two projections together.*

The **Run Monitor** lists both scenarios (30), each with its own result (`[24]` and `[25]`), and below them the jobs, 55 per scenario: one for each tile of each iteration (31). Each job's line names its tile (Mask), its iteration and the year it is on. The jobs first show *Initializing* while each loads its copy of the inputs, about 15 minutes for P26. Plan memory for all of them at once (section 5.3): for P26, about 5 GB per job, so about 520 GB for 110 jobs. With less memory, lower **Maximum number of jobs**; the jobs then run in turn. Run together on 110 jobs, the two P26 projections took 1 hour 55 minutes each: about 1 hour 10 minutes for the jobs and 22 minutes to merge their results.

![The Run Monitor with P26 - Projection ACCESS-CM2 ssp245 (result 24) and P26 - Projection ACCESS-CM2 ssp585 (result 25) both Running, marked 30, and below them the ST-Sim jobs of result 24, each simulating one iteration of one tile (Mask 1, Mask 2) at timestep 2025 or 2026, marked 31](images/fig-7.15.png)

*Figure 7.15. Two projections running at once: 55 jobs each, one per tile and iteration.*

### 7.3 Climate effects and options

A Projection Climate result carries more than temperature and rain. This section describes the three other effects it can add: the response of growth to rising CO2, fire years that follow the climate, and sea-level rise. Mortality's two settings are described with the event itself (section 3.9).

#### 7.3.1 CO2 fertilization

A Projection Climate scenario also lets growth respond to rising CO2. With the default, **Central**, growth under SSP2-4.5 is 3 to 8% higher by 2050 than the same climate future without CO2. Only projections that depend on a Projection Climate result get the effect.

In each projection year stage 11 multiplies the growth of forest, shrubland, grassland and wetland classes by:

```latex
m_t = 1 + \beta \ln\left(\frac{CO_{2,t}}{CO_{2,ref}}\right)
```

CO2 is the SSP's global annual mean (Meinshausen et al. 2020, the concentrations CMIP6 used). The reference is the CO2 of the Build's historical end year, 423 ppm for 2023 under SSP2-4.5. Only the rise after the historical end counts, because the growth curves are fitted to FIA remeasurements that already carry the historical CO2. The multiplier is its own Flow Multiplier Type, **CO2**, so it multiplies with the climate and site productivity multipliers.

The betas come from a review of free-air CO2 enrichment (FACE) experiments, global syntheses and inventory studies. They match biomass production, the growth flow into the live pools, not photosynthesis and not the stock change.

| Vegetation type | Low | Central | High |
| --- | --- | --- | --- |
| Forest, ectomycorrhizal (ECM), age 0-25 | 0.20 | 0.45 | 0.65 |
| Forest, ECM, age 76 and older | 0.05 | 0.30 | 0.45 |
| Forest, arbuscular (AM), age 0-25 | 0.10 | 0.30 | 0.65 |
| Forest, AM, age 76 and older | 0.00 | 0.15 | 0.35 |
| Forest type with no ECM share | 0.05 | 0.25 | 0.55 |
| Shrubland | 0.00 | 0.15 | 0.40 |
| Grassland | 0.10 | 0.30 | 0.60 |
| Woody wetland | 0.00 | 0.20 | 0.30 |
| Emergent wetland | 0.00 | 0.20 | 0.35 |
| Pasture | 0.15 | 0.35 | 0.55 |
| Cropland | 0.10 | 0.20 | 0.30 |

A forest type's beta mixes the ECM and AM rows by its ECM share of live basal area in FIA, by ecodivision where FIA has 30 or more plots (the species types of [Jo et al. 2019](https://doi.org/10.1126/sciadv.aav6358)). Douglas-fir is 0.94 ECM and takes nearly the ECM values; Redwood is 0.20 ECM. Forest betas taper with stand age, from the young value at 0-25 years, two thirds and one third of the way at 26-50 and 51-75, to the mature value from 76. No study gives an age threshold, so the taper is a modelling choice. Agriculture has no growth in the package's carbon rates, so its betas change nothing unless a library gives it growth. A beta of 0.10 is about 2% more growth per 100 ppm from 425 ppm.

The **CO2 fertilization** group of **Projection > Climate** (Figure 7.3) sets the effect:

- **CO2 fertilization**: None, Low, Central or High (blank = Central). None turns the effect off. A Build can set its own in Climate Options (section 3.4), which is how an ensemble member carries a CO2 response of its own. Stage 11 then uses the Build's series in place of the choice here, with that series' default betas (the CO2 Betas table is left out when it is for another series). The page says so in red, and the run log names the series and where it came from.
- **CO2 ceiling (ppm)**: blank = none. A ceiling holds CO2 at that level; 600 ppm keeps the effect within the range of the forest experiments.
- **Reference CO2 (ppm)**: blank = the SSP's CO2 in the historical end year.
- **CO2 Betas**: the chosen series' betas, loaded for the strata of the Build the scenario depends on: one row per class, a row per age band for forest, and a row per stratum where a forest type's ECM share differs by ecodivision. Edit a row to change a beta; a class with no row takes the series' default. Choosing another series reloads the table, asking first if it was edited; **Load the defaults** reloads it on demand.

The result's **CO2 Fertilization Betas** sheet lists every beta stage 11 used, its ECM share, its source (marked edited when it differs from the default) and its multiplier in the last year. **CO2 Series** gives each year's CO2, the reference and ln(CO2 / reference). The run log gives each vegetation type's beta range and last-year multiplier.

In the Puget Lowlands test (ACCESS-CM2, SSP2-4.5, to 2050, Central), CO2 rose from 426 to 507 ppm. The 2050 multipliers were 1.03 to 1.08 for forest, 1.03 for shrubland, 1.05 for grassland and 1.04 for wetlands. Against the same climate future without CO2, growth was 1.2% higher in 2030 and 4.8% higher in 2050, and ecosystem carbon in 2050 was 365.3 Tg C against 363.1 (+2.2 Tg C: 1.7 live, 0.5 dead organic matter).

To separate the CO2 effect from the climate's, make two Projection Climate scenarios of the same LOCA2 run, one with **CO2 fertilization** None and one with Central, and a projection on each. Stage 11 copies the Build's flow multipliers into its result along with the CO2 rows, so rerun the Projection Climate scenario after rerunning the Build.

#### 7.3.2 Fire that follows climate

A projection's fire years can follow its climate. Burned area in the western pyromes rises with the heat and dryness of the fire season: across 71 pyromes and 1984-2023, the hot and dry years burned the most. The climate draw keeps the empirical method and only changes which historical year each projection year takes.

- **The index.** A fire season is May to September. Its index is the season's mean maximum temperature less its precipitation, each in standard deviations of 1984-2014 (PRISM 800 m), so hot and dry years score high.
- **The draw.** Each projection year draws at random among the historical years whose index was nearest its own (10 by default). The LOCA2 run is first put on PRISM's scale by the delta method, so a model's own bias drops out.
- **What it sets.** The drawn year sets the study area's burned area and its mix of high, medium and low severity. Where fire goes (slope selectivity or the burn probability) and how large the fires are stay as the setup made them.
- **The bound.** The draw stays among years on record. A projection year hotter than every year on record draws among the hottest, so burned area does not climb beyond what the record has seen.

To switch it on:

1. On the Projection Setup's **Projection > Fire** page, set **Fire years** to *From the Projection Climate result* (section 6.5), and run the setup.
2. Make the Projection Climate scenario depend on the Build result and, above it, on that Projection Setup result (add the Build first; section 7.1, step 2). Without the setup result, stage 11 stops. Check that its log has lines beginning *Fire and Climate*.
3. On the Projection Climate scenario's **Projection > Fire and Climate** page, leave the defaults or change them (table below), and run it.
4. Make the projection depend on the setup and the Projection Climate result as usual.

| Setting | Default | What it does |
| --- | --- | --- |
| Fire years | Climate analog draw | The analog draw, or the setup's own random draws (no climate) |
| Analog years | 10 | How many of the nearest historical years each projection year draws among. Fewer follow the climate more closely but repeat a handful of years; 10 keeps the big fire years of the record within reach of a hot future |

Every projection from a setup switched this way needs a Projection Climate result made this way. The Projection Climate result's Projection Results > **Fire and Climate by Year** table lists each projection year's index, the years it could draw, and its expected burned area under the setup's draw and the climate draw, with the reference years beside them. The stage 11 log has lines beginning *Fire*.

In Southern Sierra Nevada (Pyrome 27, ACCESS-CM2, five iterations, 2024-2050) the climate draw burned 401 km2 a year under SSP2-4.5 and 375 km2 under SSP5-8.5, against 280 km2 for the random draw. Fire emissions rose by about 5 Tg C over the period, and net biome productivity was roughly halved. The draw is tested in that pyrome only. Grass and shrub pyromes (Great Basin, Snake River Plain) follow the previous year's rain more than the fire season's heat, which this index does not use.

#### 7.3.3 Sea-level rise

A Projection Climate scenario can drown coastal marsh as the sea rises. Each projection year, the rise at the study area (Sweet et al. 2022 scenarios, local land sinking included) less the marsh's accretion picks the NOAA Sea Level Rise Viewer marsh migration map to read: the class each pixel takes at that rise, read at 30 m (the 10 m pixel at the centre of each 30 m cell of the NLCD grid, the resolution of the land-cover record the accretion is fitted to). Marsh that the maps turn to water becomes Wetland Change: to Water, and marsh they turn to unconsolidated shore becomes Wetland Change: to Barren. The cells are placed whole, ranked by the share of their pixels that changed, as the historical water change is (section 3.10). The carbon of drowned marsh follows the Build's Wetland Change Carbon page. Marsh also moves inland where the maps show it (Marsh migration, below).

1. **Download the maps.** Tick **NOAA SLR Viewer marsh migration** (SeaLevelMarshFolder) on the Data Download page (section 1.6.4) and run it for the study area: 21 maps for each coastal state the region reaches, a few minutes and about 50 MB for a refuge. The Sweet scenarios ship with the package. The maps cover the coastal states of the lower 48 except Florida; an inland region is recorded with a note and no maps. The first Projection Climate run that needs them puts each state's maps on the 30 m grid once, as one file beside them (\<state>\_MarshMigration\_30m.tif, a few minutes for a large region); later runs read that file.
2. **The Projection Setup is a dependency** of the Projection Climate scenario, above the Build result, as for every Projection Climate scenario (section 7.1, step 2). Its transition maps are carried into the climate result.
3. **Open Projection > Sea Level** and tick **Sea-level rise** at the top. The page names the scenario a blank follows for this scenario's SSP (from its Climate page) and says what the accretion setting now does; on a result it shows what the run used.
4. **Projections list the Projection Climate result on top**, as every projection does (section 7.2, step 9): the climate result, then the setup, then the Build. The climate result holds the setup's transition maps with the sea-level ones added; listed below the setup, its sea-level maps would be hidden and the projection would run with no sea-level rise. tools/new-projection.R puts it in this order by itself.

| Setting | Choices | Default (blank) |
| --- | --- | --- |
| Sea-level rise (tick box) | Ticked or not | Off |
| Marsh moves inland (tick box) | Ticked or not | Ticked |
| How high the sea rises | 0.3, 0.5, 1.0, 1.5 or 2.0 m of global rise by 2100 (Sweet et al. 2022) | By the climate scenario: SSP1-2.6, SSP2-4.5 and SSP3-7.0 take 0.5 m, SSP5-8.5 takes 1.0 m |
| Percentile | Low, median or high | Median |
| Marsh accretion: a rate I set | 0-30 mm a year | From the record (below) |
| Marsh accretion: from the record, at a percentage of its rate | 0-200% (a slider) | 100% |

**Accretion from the record.** Marsh builds up as the sea rises. The stage applies the same rule to the Build's history, from 1992 to its last year, and finds the slowest accretion at which the maps lose no more emergent wetland to open water and shore than the annual NLCD shows. Only the loss counts: marsh the record gained inland (swamp forest and farmland turning to marsh) does not offset it, or the gains would hide the drowning. Where the record shows little loss, that is about the past rate of rise: the marsh is taken to keep pace at that rate and to lose ground as the rise outpaces it. The percentage slows or speeds it (50 halves it). A rate set on the page overrides both.

**Marsh migration** (the tick box **Marsh moves inland**, on by default). Dry land, farmland and swamp forest that the maps turn to salt or brackish marsh become Wetland Change: to Estuarine Emergent, and those they turn to fresh marsh become Wetland Change: to Palustrine Emergent. Fresh marsh that turns salty becomes Estuarine Emergent. Developed land never migrates. Cells are placed whole by rank, as for drowning, and a cell that migrated can drown later. NOAA's first half foot already holds much land at marsh height (in Dorchester County, MD, 304 km2 at 0.5 ft against 30-50 km2 at each later step), so read at the full rise the maps would turn far more land to marsh than the record shows. Migration is therefore read at the rise less its own lag, fitted to the record as accretion is: the slowest rate at which the maps move no more land into emergent wetland since 1992 than the annual NLCD shows (forest, shrub, grass, farmland and woody wetland that became emergent wetland). Migration needs a Build made with lucasCore 2.5 or later; with an older Build, untick it or build again.

**Carbon of land that becomes marsh.** The plants die in place: stems become standing dead wood, coarse roots belowground dead wood, and leaves and fine roots litter. Nothing is emitted at the change and the soil stays with the cell; the dead pools then decay at the marsh class's rates.

The Projection Climate result's Projection Results > **Sea Level by Year** table lists the rise, the accretion, the net rise and the area the maps change and the stage placed each year; the stage 11 log has lines beginning *Sea Level*.

In Sabine National Wildlife Refuge (Louisiana, 150 m, SSP2-4.5), relative sea level rose 24 cm from 1992 to 2023 while the record's marsh held, so accretion came out at 7.7 mm a year. With 0.5 m by 2100, 12.3 km2 of marsh drowned by 2053 and 31.9 km2 by 2100; with 1.0 m, 20.6 km2 by 2053 and about 110 km2 to water and 146 km2 to shore by 2100.

In Dorchester County, Maryland (SSP2-4.5, one iteration, 2023-2100), the record from 1992 to 2023 lost 7.6 km2 of marsh to water and shore and gained 16.5 km2 inland. Accretion came out at 5.7 mm a year and the migration lag at about 6 mm a year. Local rise from 2023 to 2100 is 65 cm with Sweet's 0.5 m and 108 cm with 1.0 m. The table compares 2100 with no sea-level rise, with 0.5 m and the record's accretion, with 0.5 m and no accretion, and with 1.0 m and the record's accretion (km2; carbon in Tg C).

| 2100 | Salt marsh | Forested wetland | Shore | Water | Total ecosystem carbon |
| --- | --- | --- | --- | --- | --- |
| 2023 (record) | 284 | 446 | 2 | 169 |  |
| No sea-level rise | 273 | 457 | 1 | 169 | 69.2 |
| 0.5 m, accretion 5.7 mm a year | 447 | 260 | 52 | 184 | 70.2 |
| 0.5 m, no accretion | 104 | 249 | 281 | 310 | 66.3 |
| 1.0 m, accretion 5.8 mm a year | 198 | 213 | 285 | 293 | 68.4 |

With 0.5 m and the record's accretion, the marsh builds up about 44 cm by 2100 and loses ground only where the remaining 21 cm reaches it, while migration onto farmland and swamp forest more than replaces it. With no accretion, or with 1.0 m, most of the southern marsh around Blackwater and the islands turns to shore and open water. The accretion setting decides most of the result: compare a run at a lower percentage before relying on one.

Limitations: NOAA's maps place pixels by elevation alone, so land behind levees drowns as open marsh would (Sabine's managed fresh marsh unit under 1.0 m); the record's accretion and migration lag are one rate each for the whole study area, so exposed islands and shores that erode faster than the average keep too much marsh (Dorchester's outer islands); the loss is interior ponding rather than edge erosion; one sea-level point serves the whole study area; and Florida is not covered.

### 7.4 Comparing runs (stage 14)

Stage 14 draws one set of figures that puts several runs side by side:

- total ecosystem carbon, and each run's difference from the baseline (the reference run), or with none ticked each projection's change since it starts;
- a map of that difference in the final year;
- the carbon fluxes, per year and by decade, and wetland methane when a run's wetlands released any;
- the transitions, carbon by pool and land cover change;
- a summary table.

Like Run Figures (section 5.6), it is a scenario of its own that depends on the Build result. It reads the runs' results and does not run ST-Sim.

1. Right-click the **Figures** folder, choose **New > Scenario** and name it (32), for example `Compare Projections`. Or copy a Run Figures scenario, paste it into the folder and rename it: a copy keeps the dependency.
2. Add the Build result as its dependency: drag `[6] P26 - Build (...)` from the Build's **Results** folder onto the new scenario. It appears under **Dependencies** (33). Stage 14 takes the model grid from it; the runs to compare are chosen on the scenario's own page.
3. On **General > Pipeline** (34), untick **Inherit values** and choose **No Data** when Studio asks. Then add **14 - Compare Runs** as the only stage, with Run Order 1 (35).

![The Explorer with \[29\] Compare Projections in the Figures folder, marked 32, and the Build result \[6\] under its Dependencies folder, marked 33; on the scenario's General tab, Pipeline marked 34 and one stage, 14 - Compare Runs with Run Order 1, marked 35](images/fig-7.16.png)

*Figure 7.16. The comparison scenario: the Build result as its only dependency, and stage 14 alone in its pipeline.*

4. On the **LUCAS Core (model builder)** tab, open Figures and Analysis > **Compare Runs** (36). The page starts empty. Click **Add a run** (37) once for each run to compare.

![The Compare Runs page with its note and no runs yet, Compare Runs in the tree marked 36 and the Add a run button marked 37](images/fig-7.17.png)

*Figure 7.17. The Compare Runs page before any run is added.*

5. Each run gets a line. Set it up from left to right:

- **✕** (38) removes the run.
- **Run** (39): pick the run from the drop-down. It lists the project's historical runs and projections, newest first, with their result Ids. For P26, pick the two projections: `[24]` SSP2-4.5 and `[25]` SSP5-8.5.
- **Baseline** (40): tick the run the others are compared with, for example a projection without a management action that the others add. Ticking one clears the others, and the page marks the ticked run as the reference run. With none ticked there is no reference run: each projection is compared with where it starts (its history's last year) and with the history's yearly rates. P26 ticks none, because neither climate future is the reference for the other.
- **Colour** (41): **auto** takes the default palette (blue, orange, red, and so on, in list order). Click the swatch to choose a colour; right-click it to go back to auto.
- **Label** (42): the name used in the figures' legends. Blank uses the scenario's name. For P26: `SSP2-4.5` and `SSP5-8.5`.

**Add a run** (43) adds another line.

![The Compare Runs page with two runs: \[24\] P26 - Projection ACCESS-CM2 ssp245 and \[25\] P26 - Projection ACCESS-CM2 ssp585. Marks: 38 the remove buttons, 39 the run drop-downs, 40 the Baseline ticks, none ticked, 41 the Colour swatches set to auto, 42 the labels SSP2-4.5 and SSP5-8.5, 43 the Add a run button](images/fig-7.18.png)

*Figure 7.18. The two P26 projections set up for comparison, with no baseline.*

The historical run does not need a line. Stage 14 finds the historical run each projection started from (through its Projection Setup's Projection Start; for P26, result `[11]`). It draws that run in black from 1985 to the projections' start year, and the projections in colour after it. Add the historical run only to give it its own label or colour.

6. Save the library and run the scenario. For P26 it takes about 15 minutes.

The figures are under **LUCAS Core > Figures and Analysis > Figures > Compare Figures (PNG)**, in the figure viewer (section 8.1). The two summary tables are also outputs, one row per run:

- **Compare Carbon Summary**: carbon at the start and end of the run, its change and its difference from the baseline; the change in live biomass and in dead wood, litter and soil; and mean annual NPP, NEP, losses to land-use and land-cover change (fire emissions and harvest) and NBP.
- **Compare Land Change Summary**: the area burned, harvested and urbanized, and the change in forest and developed area.
- **Compare Cost Summary** (projections with management actions that carry a cost, from the Post-Disturbance Recovery, Forest Management or Fuel Treatments pages, and the Transition attributes output, which the Build turns on): costs, revenue and net cost of the actions over the run (the mean of the iterations, and the lowest and highest iteration), the extra net cost over the baseline, the carbon gained over it (total ecosystem carbon at the end; harvested wood is not counted), and USD per Mg C and per Mg CO2e. No carbon gained: no ratio. Each iteration draws its own costs from their ranges, so run several iterations to see the spread.

To save the figures to a folder, use **Export > LUCAS Core > Compare Figures (PNG)**, as for Run Figures.

The P26 comparison is result `[35]`. It took 15 minutes and drew 14 figures: total ecosystem carbon as lines and as maps, the average annual probability of fire, of drought and insect mortality and of harvest, carbon against the carrying capacity, carbon fluxes per year and by period, harvested wood products, wetland methane, transitions per year, land area change by cover group, and the two summaries. Its log lists each run and its role: the historical run `[11]`, added automatically, then the two projections. With no baseline ticked, each projection is compared with where it starts. The log also checks that the projections end in the same year.

![Figure 1 of the comparison: (a) total ecosystem carbon from 1985 to 2050, the historical run in black and the two projections in colour after 2023 with the range of their iterations shaded, both ending at 475 Tg C; (b) the change since 2023, -29.4 Tg C under SSP2-4.5 and -29.3 under SSP5-8.5 in 2050, SSP5-8.5 the lower of the two until about 2040](images/fig-7.19.png)

*Figure 7.19. Total ecosystem carbon in the P26 runs, and each projection's change since it starts in 2023. The shading is the range of the 11 iterations.*

In P26 the two climate futures end at the same place (Figure 7.19): 475 Tg C in 2050, about 29 Tg C below the 505 Tg C the projections start with. SSP5-8.5 falls faster at first, about 18 Tg C down by 2030 against 6 under SSP2-4.5, and the two meet around 2040. The spread across the iterations is much wider than the gap between the scenarios: from 51 Tg C lost to 6 gained under SSP2-4.5, and from 63 to 7 Tg C lost under SSP5-8.5. The maps (Figure 7.20) show where the losses lie. They come from the runs' spatial output, which holds one iteration, so their totals differ from the means.

![Figure 2 of the comparison: three maps of P26. (a) total ecosystem carbon in 2023 at the end of the historical run, 504.8 Tg C; (b) SSP2-4.5, change from 2023 to 2050, -33.8 Tg C; (c) SSP5-8.5, change from 2023 to 2050, -38.7 Tg C; brown less carbon, green more, the losses in patches where fires burned](images/fig-7.20.png)

*Figure 7.20. Total ecosystem carbon where the projections start, and each projection's change from 2023 to 2050.*

The carbon summary (Figure 7.21) shows where the carbon goes. Growth holds up: NPP averages 12.5 and 12.4 Tg C per year, against 12.3 in the history. Fire and harvest take about 2.6 Tg C per year, against 1.9 in the history, so net biome productivity is -1.1 Tg C per year under both futures. The two differ in which pools lose: live biomass loses 19.1 Tg C under SSP2-4.5 and 15.3 under SSP5-8.5, and dead wood, litter and soil lose 10.2 and 14.0. The HWP and NBP + HWP columns come from the Wood Products results (section 7.5).

![Figure 13 of the comparison, the carbon summary: one row for the history and each projection with carbon at the end, its change with the range of the iterations, live biomass change, dead wood, litter and soil change, and mean NPP, NEP, losses, NBP, HWP and NBP + HWP](images/fig-7.21.png)

*Figure 7.21. The carbon summary of the comparison (also the Compare Carbon Summary output).*

The land change summary (Figure 7.22) shows that the two projections harvest and urbanize the same area (about 1,735 and 172 km²), lose the same area to drought and insects (about 140 km²) and gain the same developed land. They also burn about the same area on average, 15,771 and 15,571 km², but the iterations range from 6,030 to 26,731 km². In P26 the fire years an iteration draws matter more to the carbon in 2050 than which of the two scenarios it follows.

![Figure 14 of the comparison, the land change summary: one row for the history and each projection with the area burned, killed by drought and insects, harvested and urbanized, with the range of the iterations, and the change in forest and developed area](images/fig-7.22.png)

*Figure 7.22. The land change summary of the comparison (also the Compare Land Change Summary output).*

### 7.5 Harvested wood products (stage 18)

Stage 18 follows the carbon a run harvests after it leaves the forest. ST-Sim moves harvested wood and the wood of land clearing to the Forestry Sector stock, and nothing flows out of it, so the run treats that carbon as stored forever. The stage sends it through products in use, landfills and dumps, and emissions, year by year, with the USFS harvested wood products model (the production approach of the US greenhouse gas inventory; Smith et al. 2006, Skog 2008, the HWP-C calculator). It is not spatial and it does not change the run: it reads the run's output and writes its own tables and figures.

What the stage does with a run:

- **Removals.** It reads the run's `LULC: Harvest` flows to Forestry Sector by transition type and forest type. Forest Harvest transitions are harvest; Urbanization and Ag Expansion are land clearing, of which a share is used (0.5 by default) and the rest burned or left to decay in the year cleared.
- **Region.** Each cell takes a Smith region from its secondary stratum's state (or county), and Oregon and Washington are split at the Cascades by ecodivision. A study area whose strata name no state needs the **Region** option.
- **Products.** Each region's factors split the wood into lumber, panels, paper, fuel and the rest, then into end uses (housing, repair, furniture, packaging and others), each with its own half-life. Discarded products go to recovery, burning, landfills and dumps.
- **Before the run.** Wood harvested before the run is still in use or in landfills when it starts. The stage builds that stock from the region's harvest history since 1906, scaled to the run's first ten years of removals.
- **Uncertainty.** It repeats the model with 100 parameter draws for each iteration (decay rates, product shares, landfill shares, the land-clearing share) and reports the mean and a 90% interval.
- **Projections.** A projection is joined to its historical run (its Projection Setup's Projection Start), so one Wood Products result covers both, and wood harvested in the history keeps decaying through the projection. Run the stage on each projection; a separate run on the historical run is needed only to look at the history alone.

Set it up like Run Figures (section 5.6), one scenario per run:

1. Right-click the **Figures** folder, choose **New > Scenario** and name it, for example `Wood Products ssp245`.
2. Add the **Build result** as its dependency, as in section 5.6, not the run.
3. On **General > Pipeline**, untick **Inherit values**, choose **No Data**, and add **18 - Wood Products** as the only stage, with Run Order 1.
4. On the **LUCAS Core (model builder)** tab, open Figures and Analysis > **Wood Products** (44) and set:
   - **Run to follow** (45): the run, from the drop-down of this project's historical runs and projections. For P26, pick `[24] P26 - Projection ACCESS-CM2 ssp245`. Blank follows the newest run.
   - **Region** (46): blank to take each cell's region from the strata; otherwise one of the ten Smith regions for every cell.
   - **Parameter draws**: draws per iteration, 100 by default; 0 runs the published values alone, with no interval.
   - **Seed**: the random seed of the draws, so a rerun gives the same result.
   - **Land clearing used**: the share of land-clearing wood that becomes products, 0.5 by default (no published source gives it).
   - **Before the run**: ticked by default, the products stock starts from the regional harvest history; unticked, it starts at zero when the run starts.
   - **A different wood products future** (47): optional parameters that change how wood is used from a start year on, described below. Leave every box blank to run the published tables as they are.
   - **Diagram** (48): where the carbon of one harvest goes, also described below.
5. Save the library and run the scenario. Each P26 projection takes about 6 minutes; the second P26 scenario, `Wood Products ssp585`, follows `[25]`, and the two can run together.
6. Open the result. Under **LUCAS Core > Figures and Analysis** it holds **Wood Products** (pools and flows by year, the mean and the interval, per iteration and over all; blank Iteration = all), **Wood Products by End Use**, **Wood Products Spin-up** (the scaling of the harvest history) and **Wood Products Figures (PNG)**. **Export > LUCAS Core > Wood Products Figures** saves the figures to a folder.

![The Wood Products page, marked 44 in the tree: Run to follow set to \[24\] P26 - Projection ACCESS-CM2 ssp245, marked 45; the Model group with Region from the strata and blank Parameter draws, Seed and Land clearing used, marked 46; Before the run ticked; the group A different wood products future with every box blank, marked 47; and the diagram's choices of region, wood, log size and years after harvest, marked 48](images/fig-7.23.png)

*Figure 7.23. The Wood Products page for the SSP2-4.5 projection: every setting at its default.*

The variables of the Wood Products sheet, all in Mg C (flows in Mg C per year):

| Variable | Means |
| --- | --- |
| Removed | carbon the run moved to Forestry Sector that year (before the run: the scaled harvest history) |
| InUse, Recovered | carbon in products in use, and in discarded products recovered for reuse |
| Landfill, Dump | carbon in landfills and dumps |
| Stored | the sum of the four |
| EmittedEnergy | emitted with energy capture: fuel, mill residue, discards burned for energy |
| EmittedNoEnergy | emitted without: other burning, decay in landfills and dumps, unused land-clearing wood |
| StockChange | the change in Stored from the year before |

**A different wood products future**. The published tables describe wood use as it has been. The parameters in this group of the Wood Products page change it from a start year on, to explore, for example, a move to longer-lived products or to more bioenergy. Each one moves carbon from one path to another, so no carbon is added or lost. They act on top of the parameter draws, so the interval stays and the whole band moves. With every box blank the stage runs the published tables as they are.

| Parameter | Blank means | What it does |
| --- | --- | --- |
| Apply from year | the projection's first year; for a historical run, its first year | The first year the parameters act. Wood harvested and products discarded before it keep the published tables. |
| Fully reached by year | at once, in the start year | The parameters are phased in along a straight line from the start year to this year. |
| Shift to long-lived products | 0 | A share, 0 to 1, of the carbon bound for paper and short-lived end uses (half-life 12 years or less, such as packaging and pallets) goes to building end uses instead (housing and non-residential buildings, 67 to 100 years). Furniture and repair and remodeling are left as they are. |
| Product lifetime multiplier | 1 | Multiplies the half-life of every product in use: 1.25 keeps products 25% longer. It acts on everything in use from the start year, earlier products included. |
| Extra share burned for energy | 0 | A share, 0 to 1, of the industrial roundwood is burned with energy capture in the year harvested instead of made into products, on top of the bark, fuelwood and mill residue already burned. The model does not credit the fossil fuel displaced. |
| Discarded wood recovered | 0.09, the last year of the table | The share of discarded solid wood recycled. Recovered products go back in use for a few years and are then discarded again. The other fates keep their proportions. |
| Discarded paper recovered | 0.50, the last year of the table | The same for paper. |
| Discards burned for energy | 0 | The share of discarded wood and paper burned with energy capture, taken in proportion from the other fates, mostly landfills. |

In general, a shift to long-lived products, longer lifetimes and more recovery raise the carbon stored, and more burning for energy lowers it. The run log names each parameter that differs from its default and the years it applies, and the figures' note line says when a result used them. A value out of range, or a start year after the run's last year, stops the stage with a message. To compare futures, make one Wood Products scenario per future, each naming the same run.

**The diagram** below the parameters shows where the carbon of one harvest goes. Choose a **Region**, **Wood** (softwood or hardwood), **Log size** and the **Years after harvest**. It follows 100 units of harvested carbon (wood and bark) with the parameters above in full effect and the published values, with no draws. From left to right: the harvest, the products in use by class, what has been discarded, recovered products and disposal sites, and what has been emitted with and without energy capture. A box gives the carbon there after the years chosen, in percent of the harvest, and a curve's width is the carbon that has passed along it. A value in bold differs from the one the default parameters give, which is shown beside it. Hover over a curve for what it is. The diagram redraws as the parameters change, so it is a quick way to see what a value does before running the stage. It is one harvest of one kind; the stage follows every year's harvest of the run by region, forest type and cause.

**Run Figures and Compare Runs** (sections 5.6 and 7.4) find a run's newest Wood Products result by its result Id, so nothing else is named. Run Figures then adds a **Harvested wood products** figure: (a) carbon stored in use and in landfills and dumps, with the interval; (b) the ecosystem's net biome productivity, the change in products, and net biome productivity with products. Compare Runs adds the same two panels with a line per run, and two columns to its carbon summary: **HWP**, the mean change in products, and **NBP + HWP**. A historical run with no result of its own takes its projection's. Run stage 18 before these stages; a run with no Wood Products result is drawn as before.

**Examples from P26.** In the SSP2-4.5 projection P26 harvested 22.4 Tg C of wood from 1986 to 2050 (13.5 by clearcut, 8.9 by selection), and cleared 1.1 Tg C, almost all for urbanization. Nearly all of it is in the Pacific Southwest region; a few cells in Nevada take Rocky Mountain South (0.05 Tg C).

Wood harvested before 1985 left 6.6 Tg C in products and landfills when the run starts. By 2050 the store holds 12.5 Tg C (11.3 to 13.7) (Figure 7.24). It grows 0.09 Tg C a year on average, about 25% of what the run removes. The SSP5-8.5 projection ends at almost the same store, 12.4 Tg C (11.3 to 13.7), because harvest is set by area, not by climate.

![Wood Products Figure 1 of the P26 SSP2-4.5 projection: (a) stacked areas of carbon in use, recovered, in landfills and in dumps, rising from 6.57 Tg C in 1985 to 12.46 in 2050, with a grey band for the interval; (b) the stock change per year, 1986 to 2050, mean +0.091 Tg C a year](images/fig-7.24.png)

*Figure 7.24. Carbon in harvested wood products from the P26 SSP2-4.5 projection (result 30, joined to historical run 11): (a) the stores by pool, the shading the 90% interval of the total; (b) the stock change each year of the run.*

In the Run Figures of the SSP2-4.5 projection (Figure 7.25), counting the products raises net biome productivity from -0.45 to -0.36 Tg C a year over 1986 to 2050. The fires of 2020 and 2021 dwarf that difference year by year.

![Run Figure 18 of the P26 SSP2-4.5 projection: (a) carbon stored in products, in use and in landfills and dumps, 1985 to 2050, 12.5 Tg C in 2050 (11.3 to 13.7), about half of it in landfills and dumps; (b) net biome productivity with and without products, the two lines almost on top of each other, with the fire years of 2020 and 2021 near -16 Tg C](images/fig-7.25.png)

*Figure 7.25. The Harvested wood products figure of Run Figures for the P26 SSP2-4.5 projection: (a) carbon stored in products; (b) net biome productivity of the ecosystem (-0.454 Tg C a year), the change in products (+0.091) and the two together (-0.363).*

Compare Runs shows the same for both projections in the HWP columns of its carbon summary (Figure 7.21). Products gain 0.10 Tg C a year from 2023 to 2050, so net biome productivity goes from -1.09 to -0.98 Tg C a year under SSP2-4.5 and from -1.08 to -0.98 under SSP5-8.5. Both stay net sources.

### 7.6 Carbon against the carrying capacity

How much carbon could this land hold? The Build answers with a **carbon carrying capacity**: what each cell would hold in live biomass, dead wood and litter under its potential natural vegetation and its natural fire regime. Run Figures (stage 13) and Compare Runs (stage 14) then show a historical run or a projection as a share of that capacity, and how far below it the land is.

**What the capacity is.** It is the *natural-regime mean*, not the old-growth maximum. A landscape that burns at its natural stand-replacing fire return interval always holds stands of every age, so its mean stock is below what an old stand holds. For each ecodivision and forest type the Build averages the type's stock curve (stage 4, after a high-severity fire) over the ages such a landscape holds: a stand burns with the same chance every year, one over the return interval (LANDFIRE, the interval the spin-up used). The old-growth end of the curve is kept as an **upper bound**.

**Which vegetation.** A cell that is forest today keeps its forest type. LANDFIRE Biophysical Settings (BpS, the potential vegetation map the reforestation transition already uses) decides only where land use has taken land off its potential:

- **developed and farmed land** takes the mix BpS gives its 30 m pixels: forest (the type stage 5 says the cell would reach), grassland, shrubland or bare ground;
- **natural grassland, shrubland and barren land** keeps its own class. The annual NLCD maps these main groups from satellite observations with relatively high accuracy, while BpS is a modeled product, so where the two disagree the capacity follows NLCD. **Carbon Assumptions > Carbon Capacity Options** can instead count such land as forest on the share of its pixels BpS maps as forest potential (see the note below);
- **emergent wetland, water and ice** keep their starting stock.

Grassland and the steady shrub classes are counted at their starting stock; chaparral and the sage family at their mature stock. Forest capacity is multiplied by the cell's site productivity multiplier, as its starting stocks are.

**What it leaves out, and its limits.**

- **Soil is not counted.** The model's soil starts from gNATSGO, which already carries the land's use, so a potential soil stock would be an assumption.
- **Replacement fire only.** Types with frequent surface fire (ponderosa pine, for one) are counted as if only stand-replacing fire shaped them, so their dead wood and litter are on the high side.
- **Today's forest type is taken as natural.** Planted pine on former hardwood land counts as its present type.
- **Fixed climate.** The capacity is built on the Build's historical climate. A projection's climate and CO2 change the run, not the yardstick.
- **Natural non-forest land is taken as natural.** Forest cleared or burned before the start year that the annual NLCD now maps as grassland or shrubland is counted at its present class, so the deficit there is missed. The Carbon Capacity Options setting counts it, at the cost of trusting BpS over NLCD everywhere: in the Yellowstone test area BpS reads 87.5% of the land as forest potential where NLCD maps 31% of it as grass and shrub, and the land's share of its capacity in 1985 falls from 86% to 60% with the setting on.

**Where to find it.** The Build writes three sheets under **Build Results**:

- **Carbon Capacity Summary**: capacity, upper bound and starting stock (Tg C) by ecodivision, secondary stratum and land cover at the start, with the starting stock as a share of the capacity;
- **Carbon Capacity by Type**: for each ecodivision and forest type, the return interval, the mean stand age under that regime, and the capacity by pool beside the upper bound (Mg C/ha);
- **Carbon Capacity Maps**: the capacity, its upper bound, its live biomass part, the starting stock of the same pools and the share of each cell counted at a forest capacity.

The run log gives the totals, the potential cover BpS found, and the starting deficit by cause. Without a BpS file (Data Sources: BpsFile; a Data Download fetches it) developed and farmed land keeps its starting stock as its capacity, and the log says so.

**In Run Figures.** Two figures are added when the Build result holds the capacity maps:

- *Carbon against the carrying capacity*: (a) the run's live biomass, dead wood and litter against the capacity and its upper bound; (b) the stock as a share of the capacity; (c) the deficit by cause in the first and last year (see below).
- A map figure of the capacity, the last year's stock and the difference.

**The causes of the deficit.** Each cell's deficit (its capacity less its stock) goes to one cause, or is divided between the last two:

- **Land use**: the cell is developed or farmed.
- **Non-forest cover**: natural grassland, shrubland or barren land whose capacity is mostly forest: forest at the start that has since converted and, with the Carbon Capacity Options setting, land BpS maps as forest potential.
- **Disturbed land**: the cell is in a disturbed class, after a stand-replacing fire, waiting to return to its forest or shrub type.
- **Live biomass**: on every other cell (land in its potential cover), its live biomass against the live part of its capacity. For forest this is stand age (stocking is in the capacity itself): stands younger than the mean age of the natural regime hold less, older stands more.
- **Dead wood and litter**: on the same cells, their dead wood and litter against the capacity's. This is mostly stand age as well: a landscape under its natural regime holds recently burned stands, which are rich in dead wood, and old stands, where it has built up again, while a landscape of middle-aged stands holds less of both. A smaller part comes from the disturbance the Build starts each stand after. The capacity's stand starts after a fire, which leaves its wood on the site as snags; the Build starts forest outside the 1900 to start-year fire perimeters after a clearcut, which takes the wood away. Where the land was never logged, **Carbon Assumptions > Spin-up** can set high-severity fire as the last disturbance of a forest type outside the perimeters.

A cause's value is net: land above its capacity counts against it. In the Yellowstone test area the land's 1985 deficit is 2.4 Tg C of live biomass (forest of 101 years on average, against a mean age of 200 under a return interval of 346 years) and 5.7 Tg C of dead wood and litter. Starting every forest type after fire instead of clearcut lowers the second to 4.3 Tg C and raises the land's share of its capacity from 86% to 88%: the clearcut start accounts for about a quarter of it, stand age for the rest.

The yearly values are in **Run Carbon Against Capacity**. A share above 100% is possible and is not an error: fire exclusion lets forest grow older than its natural regime would.

**In Compare Runs.** One figure shows each run's share of the capacity through time and each projection's deficit in its last year by cause; **Compare Carbon Against Capacity** has a row per run.

## 8. Viewing results

A result is read in three ways: the lucasCore figures, drawn by stages 12, 13, 14 and 18 (section 8.1); the summary tables each stage saves; and the charts and maps Studio draws from a run's ST-Sim output (section 8.2).

### 8.1 The figures

Stages 12 (Build Figures), 13 (Run Figures), 14 (Compare Runs) and 18 (Wood Products) save their figures as PNG files in the result scenario. Studio shows them in a figure viewer:

1. Double-click the result scenario (1), for example the comparison result `[35]`, and open the **LUCAS Core (model builder)** tab.
2. Under **Figures and Analysis > Figures**, open the figure page (2): **Build Figures (PNG)**, **Run Figures (PNG)** or **Compare Figures (PNG)**. It opens on the first figure.
3. Pick a figure from the drop-down at the top (3), which lists each figure by number and title, or step through them with **< Previous** and **Next >** (4), or with the left and right arrow keys.
4. The figure fills the page, with its caption below it (7). To see it at full size, click **Open full size** (5) or double-click the figure: it opens in Windows' image viewer.
5. **Save as...** saves the figure shown; **Save all...** (6) saves every figure of the result to a folder you choose. This does the same as the **Export** tab (section 4.5), without leaving the page.

![The figure viewer on result 35: the result in the Explorer (1), Compare Figures (PNG) under Figures and Analysis > Figures (2), the figure drop-down showing Figure 1. Total ecosystem carbon (3), the Previous and Next buttons (4), Open full size (5), Save all, beside the count of 14 figures (6), Figure 1 of the comparison filling the page, and its caption below (7)](images/fig-8.1.png)

*Figure 8.1. The figure viewer, here on the comparison result `[35]`.*

The viewer only reads the files: they stay in the library's data folder, under `<library>.ssim.data\Scenario-<result id>\lucasCore_Output...Figure`.

### 8.2 Charts, maps and summary tables

Studio can also draw its own charts and maps from a run's ST-Sim output: the yearly tables (state classes, transitions, stocks and flows) and the maps the run wrote (section 5.2, Output Options). They are made in the **Charts** and **Maps** tabs of the panel below the Explorer, for the runs added to the results list (select the runs in the Explorer, right-click, **Add to Results**). This is standard SyncroSim and works for a lucasCore run as for any ST-Sim run; the SyncroSim documentation (docs.syncrosim.com) describes it. The Run Figures and Compare Runs figures cover most of what such charts and maps would show.

Each stage also saves summary tables in its result: Appendix A lists them by stage and says where each group is in the tree. One of them, **Validation**, holds every stage's checks with **Pass** or **Fail**: look there first when a result looks wrong.

## 9. Troubleshooting

Most problems are one of a small number of causes. A lucasCore stage that stops says why, and its message usually names the page to change.

### 9.1 Where to look first

1. **The run log** (section 4.3). The reason a run stopped is in its last lines. Open it from the Run Monitor, or from the result's **General** tab.
2. **Validation**, the result's **LUCAS Core > Validation** page (section 4.4). Every stage adds its checks there, with **Pass** or **Fail** and the numbers behind each.
3. **Data Sources**, in the project's settings (section 1.5). The mark beside each dataset says whether it was found, and where.

Problems with a Data Download have their own list in section 1.6.6.

### 9.2 Installing packages and opening a library

| What you see | Why | What to do |
| --- | --- | --- |
| lucasCore warns about missing datasheets when you add it, and is not added | lucasCore was added before stsim | Start again from a new empty library and add stsim first (section 1.3) |
| A warning triangle beside a package, and a run log that says a package was built for another or an undetermined version of SyncroSim | SyncroSim's own check of the package's version | Nothing. It does not affect runs |
| *The Library was opened successfully, but some Packages failed to load*, and lucasCore has a red warning mark on the Packages page | The lucasCore version the library records is not installed on this computer. Studio looks for it online first and may say it cannot connect | Install that version's package file (section 1.1), or change the library to a version that is installed (section 1.7) |
| A page this guide describes is missing, or looks different | The library still uses an earlier lucasCore | Check the version on **General > Packages**, and update the library (section 1.7) |
| Studio will not open the library, or a run stops saying the database is locked | Another program has the library open: a second Studio, the SyncroSim console, or a script reading the `.ssim` file | Close the other program and try again. Do not read a library with your own scripts while it is running |

### 9.3 A run that stops

| What you see | Why | What to do |
| --- | --- | --- |
| The run stops within seconds, saying there is no Build result or that the scenario must depend on a Build result | The scenario has no dependency, or the wrong one | Add the result it needs to the scenario's **Dependencies** (chapter 2 lists what each scenario depends on) |
| *Data Sources: ... is not set and is not in Data Sources Home*, or that a dataset was not found or does not cover the study area | The stage cannot find a national dataset for this study area | Run a Data Download scenario for the study area (section 1.6), or set the dataset's path on the Data Sources page (section 1.5) |
| Stage 1 stops and names tertiary units | The study area's tertiary map has units the project's list lacks | Press **Update** on the Build Options page, then run again (section 3.3.5) |
| A stage ends with *validation check(s) failed* | A check on what the stage made did not pass | Open **Validation** and read the failed rows. The detail column gives the numbers |
| A message that begins with a page's name, such as *Climate:* or *Projection Allocation:* | A setting on that page is missing or does not fit the others | Open the page the message names and change what it says |
| A message that says to run the Projection Setup again | The projection asks for years or draws its Projection Setup did not make | Run the Projection Setup again, then the projection (chapter 6) |
| An R error that there is no package of some name | An R package is missing from the R that SyncroSim runs | Install it in the R named on the library's **System > Tools > R** page (section 1.4) |

Do not change a library, or install or change a package, while a run is going. Let the run finish first.

### 9.4 The data release

| What you see | Why | What to do |
| --- | --- | --- |
| The check that no file passes ScienceBase's 30 GB fails | A table of every iteration, or a zip of maps, is too large | Choose a summary across the iterations, fewer iterations to map, or fewer strata on **What to Include** (section B.4) |
| The stage will not write to the release folder | The folder already holds files | Choose a new or empty folder |
| The stage fails with a list of what is still to supply | The release status is Provisional or Approved and something is missing | Fill in the Release Information page, or set the status to Draft while you work (section B.3) |
| The summary says mp did not run | The path to `mp.exe` is not set | Set it on the Data Sources page (section B.7) |

### 9.5 Reporting a problem

Send the whole run log, the lucasCore version from **General > Packages**, and the failed rows of **Validation**.

## Appendix A. Summary outputs by stage

Besides the inputs they write for ST-Sim, the lucasCore stages save summary tables in their result scenario. Open a result on its **LUCAS Core (model builder)** tab. The Build's sheets are under **Build > Build Results**, the Projection Setup's and Projection Climate's under **Projection > Projection Results**, and the figures and comparison tables under **Figures and Analysis**. **Data Sources Used** and **Validation** are at the foot of the LUCAS Core tree. A sheet is listed when the result has rows for it. They are ordinary SyncroSim tables, so a sheet can be copied into a spreadsheet (select its rows, Ctrl+C) or read with rsyncrosim (`datasheet(result, "lucasCore_<name>")`, with the name in the second column).

**The Build** (stages 0 to 8):

| Sheet | Name | Stage | What it holds |
| --- | --- | --- | --- |
| Strata Summary | OutputStrataSummary | 1 | Each primary, secondary and tertiary stratum unit, with its Id and its area in cells. |
| State Class Summary | OutputStateClassSummary | 5 | Each state class in the start year: its area in cells and mean age. |
| Stand Age Summary | OutputStandAge | 5 | For each forest type and rule (the age map, the stand age raster, the manual age for the forest type, an earlier age map, undisturbed forest of its type): the cells whose start-year age it set, their mean age, and the mean age the age map gave them (section 3.3.2). |
| Stand Age Summary: Cut Stands | OutputStandAgeCut | 6 | The same for forest cells clearcut between the start year and the age map's year, whose ages stage 6 sets from its harvest maps. |
| Stand Age by Age Class | OutputStandAgeDistribution | 5 | The share of the forest in each stand age class in the start year, and the median age, for the age map, the FIA plots inside the study area and the Build; for all forest and for each forest type with at least 10 plots. Build Figures draws it. |
| Stand Age Matched to FIA Plots | OutputStandAgeFia | 5 | With Match the age map to the FIA plots on: for each forest type matched, its plots and cells and the median age in the age map, on the plots and after matching. |
| Forest by Tree Canopy Cover | OutputForestCover | 5 | With Forest Cover = Annual NLCD and tree canopy cover: per forest type, the cells the canopy rule made forest, what NLCD maps them as in the start year, and how many NLCD maps as forest later (section 3.3.3). |
| Forest by Tree Canopy Cover: Map | OutputForestCoverMap | 5 | The share of each cell's 30 m pixels that pass the canopy rule, with the threshold and gate the Build ran with. |
| Forest Stocking | OutputForestStocking | 8 | With Forest Cover: stocking by tree canopy cover: for each forest type, the cells, those mature enough for a multiplier of their own, their mean canopy, and the mean, 10th and 90th percentile of the multiplier (section 3.3.3). |
| Forest Stocking: Maps | OutputForestStockingMap | 8 | The stocking multiplier and the mean tree canopy cover of each cell. |
| Forest Area Check (FIA) | OutputForestAreaCheck | 5 | The Build's forest share of the land in the start year, the modal NLCD's, and FIA's forest land share for the study area with its standard error and plot count (section 3.3.3). |
| Land Cover Layers | OutputLandCoverLayers | 5 | The forest type, grassland and shrubland type, wetland type and "forest in any year" maps behind the state classes. |
| Annual NLCD (model grid) | OutputNlcdAnnual | 5 | The NLCD land cover map of each year, resampled to the model grid; stage 6 reads the change between years. |
| Spin-up Return Intervals | OutputReturnInterval | 5 | The replacement-fire return interval used to spin up each ecodivision and state class. |
| Soil Carbon Targets (gNATSGO) | OutputSoilTarget | 5 | Mean soil organic carbon by ecodivision and state class, the target the spin-up is calibrated to. |
| Growth Curve Parameters | OutputGrowthParameter | 2 | The fitted merchantable volume curve of each ecodivision and state class: method, FIA plots, lag and parameters. |
| Carbon Curve Parameters | OutputCarbonParameter | 2 | The fitted live carbon curve and how it splits into foliage, roots and merchantable wood. |
| Growth Curve Report | OutputGrowthReport | 2 | A PDF of every growth curve against its FIA plots. |
| Decay Calibration | OutputDecayCalibration | 3 | The decay multipliers fitted to FIA dead wood, litter and soil for each ecodivision and state class. |
| Carbon Rates | OutputCarbonRate | 3 | Every live turnover and dead organic matter rate each ecodivision and forest type runs with, with its base rate, temperature effect, decay multiplier and source. Its page has ecodivision and forest type drop-downs. |
| Historical Transition Summary | OutputTransitionSummary | 6 | The area of each transition group in each historical year, from the record: what the historical run should reproduce (section 5.5). |
| Minimum Harvest Ages | OutputHarvestAge | 6 | The minimum age of each forest type's clearcut and selection, the FIA and study area values behind it, and where it came from (section 3.6). |
| Climate Multiplier Summary | OutputClimateSummary | 7 | Each climate multiplier (growth, decay) per year: the study-area mean and the cell range. |
| Initial Stock Summary | OutputInitialStockSummary | 8 | Starting carbon by state class: live, dead organic matter and soil, in Mg C/ha, and the total in Tg C. |
| Carbon Capacity Summary | OutputCarbonCapacity | 8 | The carbon carrying capacity (live biomass, dead wood and litter under potential natural vegetation and its natural fire regime), its upper bound and the starting stock, in Tg C, by ecodivision, secondary stratum and land cover at the start (section 7.6). |
| Carbon Capacity by Type | OutputCarbonCapacityType | 8 | For each ecodivision and forest type: the return interval, the mean stand age under it, and the capacity by pool beside the old-growth upper bound, in Mg C/ha. |
| Carbon Capacity Maps | OutputCarbonCapacityMap | 8 | Maps of the capacity, its upper bound, the starting stock of the same pools and the share of each cell counted at a forest capacity. |
| Build Stages | OutputBuildStage | 0 to 8 | Which stages ran in this Build and which were copied from an earlier result (section 4.6). |
| Study Area Boundary | OutputStudyBoundary | 1 | The outline of the study area as a file (study-area-boundary.geojson). |
| Site Productivity | OutputSiteProductivity | 2 | With Site productivity = TreeMap site class: the growth multiplier of each site class, by forest type and ecodivision (section 3.3). |
| FIA Draws: Growth Curve Parameters, Carbon Curve Parameters, Merchantable Volume Curves, Live-Tree Carbon Curves (CBM pools), Initial Stock Curves (spin-up) | DrawGrowthParameter, DrawCarbonParameter, DrawVolumeCurve, DrawCarbonCurve, DrawInitialStockCurve | 2 and 4 | With FIA draws on: the parameters and curves of each draw, which an iteration of a run takes in place of the central ones. |
| Stand Age Maps | OutputStandAgeMap | 5 | The stand age maps behind the start-year ages (section 3.3.2). |
| Site Class Shares (TreeMap) | OutputSiteClassMap | 5 | Seven maps: the share of each cell in each FIA site class, from its TreeMap plots. |
| Non-Forest Productivity | OutputNonForestProductivity | 8 | With a grass and shrub, tidal marsh or cropland productivity setting on: the multipliers by ecodivision and class (section 3.3). |

**The Projection Setup** (stages 9 and 10) and **Projection Climate** (stage 11):

| Sheet | Name | Stage | What it holds |
| --- | --- | --- | --- |
| Projection Rates | OutputProjectionRate | 9 | The mean, smallest and largest yearly area of each transition group in each unit over the reference years. |
| Projection Schedule | OutputProjectionSchedule | 9 | The historical year each projection year draws, per iteration and sampling set. |
| Historical Fire Sizes | OutputFireSize | 9 | The size distribution of recorded fires, which the projection's fires follow. |
| Fire Slope Selectivity | OutputFireSlope | 9 | How often each slope class burned, relative to the average. |
| Suitability Summary | OutputSuitability | 10 | The fit of each suitability surface: the covariates used and how well they predict the record. |
| Suitability Response Curves | OutputSuitabilityCurve | 10 | The effect of each covariate along its range, for each surface. |
| Suitability Maps | OutputSuitabilityMap | 10 | Each suitability surface as a map (0 to 1). |
| Historical Patch Sizes | OutputPatchSize | 10 | The sizes of each year's patches of change, by size class. |
| Climate Multiplier Summary | OutputClimateSummary | 11 | As for stage 7, for the projection's climate future. |
| Land Use Multipliers Applied (by unit and year) | OutputLandUseDemand | 9 | The multiplier each Land Use Change card applied to the drawn area (section 6.3). |
| Post-Disturbance Recovery (as set up), Forest Management (as set up), Fuel Treatments (as set up) | OutputManagementAction, OutputForestManagement, OutputFuelTreatment | 9 | The management actions of each page as the setup wrote them for the projection. |
| Fire Severity Patches (the record fit and the high-severity rule) | OutputFireSeverity | 9 | The record's mix of severity by vegetation type and the cells that start inside the high-severity window (section 6.5). |
| CO2 Fertilization Betas, CO2 Series | OutputCo2Beta, OutputCo2Series | 11 | The growth response to CO2 the climate result used, and the CO2 concentration by year (section 7.3.1). |
| Mortality and Climate by Year, Fire and Climate by Year, Sea Level by Year | OutputMortalityClimate, OutputFireClimate, OutputSeaLevel | 11 | What the climate future does to drought and insect mortality, to the fire years drawn (section 7.3.2) and to the sea level (section 7.3.3), year by year. Each is written when its option is on. |

**Figures and comparisons** (stages 12 to 14): **Build Figures (PNG)**, **Run Figures (PNG)** and **Compare Figures (PNG)** open in the figure viewer (section 8.1). Stage 14 also writes **Compare Carbon Summary**, Compare Land Change Summary and, with management costs, Compare Cost **Summary** (section 7.4). Stage 18 writes Wood Products, Wood Products by End Use, Wood Products Spin-up and Wood Products Figures (PNG) (section 7.5). With a Build that holds the carbon capacity, stage 13 writes **Run Carbon Against Capacity** and stage 14 **Compare Carbon Against Capacity** (section 7.6).

**The other stages.** Stage 15 (Data Download) writes **Download Results**, under the Data Download group: one row per dataset with its status (section 1.6.5). Stage 16 writes **Model Record (FGDC metadata)**, and stage 17 **Data Release** and **Release Contents**, all under the Data Release group (Appendix B). Stages 1 to 14 each add the datasets they read to **Data Sources Used**.

**Validation.** Every stage adds its checks to **Validation**: one row per check, with the stage, what was checked, **Pass** or **Fail**, and the numbers behind it. The same lines are in the run log. Look here first when a result looks wrong.

## Appendix B. USGS metadata and data release

This appendix is for USGS staff. You do not need any of it to build or run a model. Stages 16 and 17 write FGDC metadata and a data release folder that follow USGS Fundamental Science Practices (Survey Manuals 502.7 and 502.8). Their wording, disclaimers and checklists are USGS's, including the publisher, the CC0 statement and ScienceBase as distributor, so anyone else would need to change them.

The stages prepare a release. They do not do the rest: people still write the abstract, review the data and the metadata, approve the release and upload it.

The worked example is the guide's Northern Sierra Nevada model (P26): one historical run and two projections, each of 11 iterations. Its results are Build `[6]`, Historical run `[11]`, the projections `[24]` and `[25]`, Data Release `[38]` and Model Record `[40]`.

### B.1 The order of the work

Each step is a scenario of its own, run on a finished result.

![The Explorer tree of the example library, with scenarios grouped in Climate, Figures, Projection Setup and Projections folders, outlined, and Data Download, Build, Historical and Data Release below them; the folder in the title bar is greyed out here](images/fig-B.1.png)

*Figure B.1. The example's scenarios. The folders are optional: drag scenarios into them to keep the tree tidy.*

| Step | Scenario | Pipeline | Depends on | Notes |
| --- | --- | --- | --- | --- |
| 1 | Build | stages 0 to 8 | none | Section 3 and section 4 |
| 2 | Historical run, and any projections | ST-Sim | Build result | Section 5 and section 7 |
| 3 | Build Figures | stage 12 | Build result | Section 4.5. Goes in the release's `model/figures` |
| 4 | Run Figures | stage 13 | Build result | Section 5.6. One per run, picked on its page. Goes in the run's `figures` folder |
| 5 | Compare Runs | stage 14 | Build result | Section 7.4. Only with two or more runs, picked on its page. |
| 6 | People and Release Information | none | none | Pages to fill in: sections B.2 and B.3 |
| 7 | Data Release | stage 17 | Build result | Section B.4. Run this last |

Stage 17 takes the newest figures that exist when it runs, so draw them first. It also writes the model record, so a release does not need stage 16. Stage 16 is an optional quick check of that record (section B.7).

Set the path to `mp.exe`, the USGS metadata parser, once, as section B.7 describes. Without it the records are still written, but they are not checked.

### B.2 The People list

Originators and the point of contact are picked from a list kept in the project, so each release picks them rather than retyping them. The package holds no names: a record names whoever you put here.

1. In the Definitions project's settings, choose the **LUCAS Core (model builder)** tab, then **LUCAS Core > People**.
2. Add one row per person. Write the name as it is cited (`Sleeter, B.M.`).
3. Add each person's ORCID and organization. They go in the record's credit, because FGDC metadata has no place for them on an originator.
4. For the point of contact, also fill in the address, city, state, postal code, phone and email. FGDC metadata requires them in every contact.

![The People page of the Definitions project, with columns for name, ORCID, organization, address, city, state, postal code, phone and email; one person's row, with the contact details greyed out](images/fig-B.2.png)

*Figure B.2. The People list, with one person. The contact details are greyed out in this figure.*

### B.3 The Release Information page

Create the Data Release scenario first (steps 1 to 3 of section B.4), then open **Release Information** on its **LUCAS Core (model builder)** tab. The line under **Release status** lists what is still missing and updates as you fill in the page.

| Field | If you leave it blank |
| --- | --- |
| Release status | Draft |
| Title, Abstract, Purpose | The stage drafts them from the study area, years and runs. Rewrite them for a real release. They go on the release's parent record; each run's record and the model record keep their own factual wording |
| Originators | Listed as still to supply. Add them in citation order: to move someone down, remove and add them again |
| Point of contact | Listed as still to supply |
| Contact email | The person's email. SM 502.7 asks for a shared group address, so that the contact outlives staff changes |
| Publisher, Publication place | U.S. Geological Survey; Reston, VA |
| Publication date | The day the stage runs. Write dates as YYYYMMDD |
| Version | 1.0. Add revision notes for a later version |
| Data DOI | Listed as still to supply. Write the full `https://doi.org/` address |
| Landing page | Left out. Only needed if the DOI does not resolve to the release's page |
| Metadata identifier | Left out. In a ScienceBase release, the Data Release team assigns it during publication. One you type goes on the parent record only |
| IPDS number | Listed as still to supply. It stays out of the published records and goes in the review packet |
| Methods citation | Listed as still to supply. SM 502.8 requires a peer-reviewed product describing the methods of derived data |
| Associated publications, More theme and place keywords | Left out. USGS Thesaurus terms and the study area's places go in by themselves |

Metadata must not interpret results. Say what the release holds and how it was made, and cite the publication that interprets it.

![The top of the Release Information page, with Draft selected and a red line, outlined, listing what is still to supply, above the Title, Abstract and Purpose boxes](images/fig-B.3.png)

*Figure B.3. Release Information. The red line lists what is still to supply.*

![The People group of the same page, outlined: an originator, Add an originator, the point of contact and the contact email](images/fig-B.4.png)

*Figure B.4. The people on the page, picked from the People list.*

### B.4 Run the Data Release

1. Create a new scenario and name it `Data Release`.
2. Drag the Build result onto it, so the result appears under its **Dependencies** folder.
3. On **General > Pipeline** (3), untick **Inherit values** if it is ticked, choose **No Data**, and add one stage: **17 - Data Release**.
4. On the **LUCAS Core (model builder)** tab, open **Data Release**. Click **Add a run** (4) once for each historical run and projection to release, and pick each from its drop-down. The word beside a run says whether it is historical or a projection.
5. Choose the **Release folder** (5). It must be empty or new, because the stage will not mix two releases; blank puts it beside the library.
6. Set **Maps every** (6) if you want fewer maps while drafting. Blank or 1 writes every year, which a real release should. The first and last years are always mapped.
7. Open **What to Include** and choose how much of the runs the release holds (see below). Every choice starts at the smaller one.
8. Fill in **Release Information** (section B.3), then save and run.

![The General tab of the Data Release scenario, with the Build result under Dependencies marked 2, Pipeline marked 3, 17 - Data Release as the only stage, and Inherit values unticked at the bottom](images/fig-B.5.png)

*Figure B.5. The pipeline: stage 17 alone, with Inherit values unticked.*

![The Data Release page, with the two projections, the historical run and Add a run marked 4, each run labelled projection or historical; the release folder, left blank, marked 5 and Maps every marked 6](images/fig-B.6.png)

*Figure B.6. The Data Release page, with the example's three runs.*

**What to Include.** A run of many iterations has gigabytes of tables and maps for each iteration, and a backup of the library holds them all again. This page sets how much of that a release holds. One set of choices applies to every run in the release, and the README and each run's record say what was chosen.

| Choice | Options | If you leave it alone |
| --- | --- | --- |
| Tables | **A summary across the iterations**: one row for each year, stratum, class and group, with the mean, minimum and maximum of the iterations and two percentiles. **Every iteration**: ST-Sim's tables as they are. **Both** | A summary |
| Percentiles of the summary | Any two, one below 50 and one above | 10 and 90 |
| Strata in the tables | **All three strata**, **Primary and secondary**, **Primary only**, or **None (the whole study area)**. A stratum left out says `All`, and its rows are added together | All three strata |
| Average carbon stocks, Average carbon flows | **Yes** or **No**. These maps are the mean of the iterations, one map a year | Yes |
| State class, Age, Transitions, Carbon stocks of an iteration | **None**, **The iterations listed**, or **Every iteration**. These are one map a year for each iteration | The iterations listed |
| Iterations to map | Numbers separated by commas, such as `1, 5, 11` | Iteration 1 |
| Groups with nothing in them | **Left out** or **Written**. A transition group that never happened in a run has maps of nothing but zeros | Left out |
| Library backup | **The model, ready to run**: the library with its Build, Projection Setup and climate results and every scenario, but without the results of the runs, their figures and wood products, so anyone can run the simulations again. **The whole library**: tens of gigabytes when it holds several runs; a backup over 25 GB is cut into parts, because ScienceBase takes no file over 30 GB. **None** | The model, ready to run |

With few iterations the percentiles are coarse: with 11, the 10th and 90th are the second lowest and second highest values. They describe the spread of the iterations and are not confidence intervals. In a summary, an iteration with no row for a combination counts as zero. A run that was itself saved without its secondary or tertiary strata has `All` in those columns whatever is chosen here.

![The What to Include page: Tables set to a summary across the iterations, the map choices with iteration 11 as the iteration to map, and the library backup set to the model, ready to run](images/fig-B.7.png)

*Figure B.7. What to Include, as the example's draft had it: summary tables, and the single-iteration maps of iteration 11.*

The example's draft, with these choices and maps every year, took 56 minutes and wrote 265 files, 14.6 GB: about 1 GB of tables and 2 GB of maps for each run, and a 5.7 GB backup. Most of the time goes to summarizing the carbon flow tables, which hold over 100 million rows for each run.

The release status decides what a blank does:

| Release status | With something missing or a check not passed | Disclaimer in the records |
| --- | --- | --- |
| Draft | The folder is written. The README, the run log and the Data Release output list what is missing | Provisional |
| Provisional | The stage fails, after writing the folder so that you can read the list | Provisional |
| Approved | The stage fails, after writing the folder so that you can read the list | Approved |

Start with a Draft. Run with a new empty folder each time.

The result's **Data Release > Data Release Summary** lists the folder, the runs, the files and their size, what mp found, and what is still a placeholder or drafted. **Release Contents** lists every file.

![The Data Release Summary of result 38: the release folder greyed out here, the three runs, 265 files, 14.649 GB, 6 records with 0 errors and 0 warnings, and the placeholders still to supply](images/fig-B.8.png)

*Figure B.8. The summary of the example's draft.*

### B.5 What the release folder holds

| Item | What it is |
| --- | --- |
| `README.txt` | What is here, what was chosen on What to Include, and in a draft what is still to supply |
| `release.xml` | The parent metadata record |
| `contents.csv` | Every file, with its size and SHA-256 checksum |
| `model/` | The model record `model.xml`, `definitions.csv`, `data-dictionary.csv`, `validation.csv`, `data-sources-used.csv`, the carbon capacity tables (`carbon-capacity.csv`, `carbon-capacity-by-type.csv`) and maps, the study area's outline (study-area-boundary.geojson, where the Build kept it), and the Build figures |
| `historical/<run>/`, `projections/<run>/` | Each run's record `run.xml`, its `tables/`, `maps/` and `figures/`, and `run-validation.csv` and `run-data-sources-used.csv` for the other results it stands on, such as the Projection Setup and climate results of a projection |
| `comparison/` | The figures and tables (`compare-carbon.csv`, `compare-land.csv`, `compare-capacity.csv`) of the newest Compare Runs result whose runs are all in this release, with its record `comparison.xml` |
| `archive/` | The library backup (`.ssimbak`) and `how-to-rerun.txt` |
| `review/` | For the reviewers. Do not upload it. It is not in `contents.csv` |

The tables are CSV. A run's `tables/` holds the state classes, transitions, carbon stocks and carbon flows, as `<table>-summary.csv`, as the per-iteration `<table>.csv`, or both, with `carbon-against-capacity.csv` and, where a Wood Products result exists for the run, its wood products tables. `data-dictionary.csv` defines every column.

Each map variable of a run is one zip of yearly cloud-optimized GeoTIFFs in EPSG:5070, with -9999 as no data. Each folder becomes one ScienceBase item, which allows 100 files, and no file may pass about 30 GB; the stage checks both. The example's runs have 50 to 52 map zips each.

![The release folder in File Explorer: archive, comparison, historical, model, projections and review folders, then contents, README and release files, with the review folder outlined](images/fig-B.9.png)

*Figure B.9. The example's release folder. Everything but the outlined* `review` *folder gets uploaded.*

### B.6 The review packet and reviews

A data release needs one data review and one metadata review, by people who did not make the data, recorded in IPDS. Give your reviewers the folder with its `review/` folder.

| File in `review/` | What it is |
| --- | --- |
| `reviewer-summary.html` | Start here: what the release holds, how it was made, simulated against recorded areas, the limits to weigh and what is still to supply |
| `data-review-checklist.html`, `metadata-review-checklist.html` | The USGS checklists, word for word, with the stage's finding and evidence beside each item it could check |
| `checks.csv`, `checklist-answers.csv` | The same, as tables |
| `mp-report.csv` | What the metadata parser found |
| `records-as-text/` | Each record in readable form, when mp is available |

The stage never ticks a box. Of the items that apply, it answers about half (47 of 87 for the example). The others, such as whether anything in the release is interpretive, are marked **For the reviewer**.

The stage's checks cover the files it wrote: map zips open and maps have the right projection and no-data value (one map from each zip), bounding coordinates match the maps, every table is read in full for duplicates, stray spaces, encoding errors and column types, dates, keywords and statements are in order, and every file is named in a record. Two findings are advice only and never fail the stage: file names over the 35 characters the checklist suggests, and links that do not answer. Try those links by hand, because some servers refuse scripts.

For the example's draft, 21 of the 24 must-pass checks passed. The three that did not were the placeholder DOI, the contact's missing phone and the missing methods citation. The summary's key numbers set each transition group's simulated area against the record the Build read: Forest Harvest, the furthest off, was 2,188 km² simulated against 2,392 recorded. A group more than 10% from the record is listed under **Limits to weigh**, which says None here. Those are for reviewers to weigh. They do not fail the stage, and the published records state the numbers without comment.

![The reviewer's summary page for the example's draft: what the release holds, how it was made, key numbers, limits to weigh, what the checks found and what is still to supply, with the checks that did not pass outlined and a contact's email greyed out](images/fig-B.10.png)

*Figure B.10. The reviewer's summary for the example's draft, with the three checks that did not pass outlined.*

### B.7 Check the model record before a release (stage 16)

You do not need this stage to make a release, because stage 17 writes the same record. Use it to check the record while you work on it: it takes about a minute, needs no run, and writes one file rather than a whole release folder. Stage 16 writes the Build's metadata record in the FGDC CSDGM standard: what the model covers, every dataset the Build read (from **Data Sources Used**) as a cited source, every stage as a process step, the validation checks, and the definitions of the state classes. It needs the Build's run log, which exists only once the Build has ended, so it has a scenario of its own.

The record describes the Build: the model's inputs and how they were made. It does not describe a run, and it holds no data. Run records (`run.xml`) and the release's parent record come only from stage 17. These are the parts of the record, with the example's beside each:

| Part of the record | What it holds | The example's |
| --- | --- | --- |
| Identification | Title, abstract and purpose, drafted from the Build; originators, point of contact, DOI and methods citation; years covered, bounding coordinates and keywords | 27,338 km² in 303,756 cells of 300 m, 1985 to 2023 |
| Data quality | The Build's validation checks, and a statement of completeness | 108 checks, all passed |
| Lineage: sources | Every dataset the Build read, as a citation | 24 datasets |
| Lineage: process steps | Each Build stage, with the data sources it read, the software versions and its run time | 9 stages |
| Spatial reference | The grid and the projection | 1137 rows by 466 columns, NAD83 Conus Albers |
| Entities and attributes | The state class map, the definitions of the state classes, and the Build's carbon capacity tables and maps | `definitions.csv` and four more files, five in all |
| Distribution and metadata | The distributor, the disclaimer and the record's own contact | U.S. Geological Survey defaults |

The title, abstract and purpose on the Release Information page do not reach this record. They belong to a release's parent record.

1. Create a new scenario and name it `Model Record`.
2. Drag the Build result onto it, so the result appears under its **Dependencies** folder.
3. On **General > Pipeline**, untick **Inherit values** if it is ticked, choose **No Data**, and add one stage: **16 - Model Record**.
4. On **Release Information**, pick the originators and point of contact (sections B.2 and B.3). Left blank, the record names no one and lists them as still to supply.
5. Run the scenario. It takes about a minute.
6. Open the result's **Data Release > Model Record (FGDC metadata)**. It lists the record, what mp found, what is still a placeholder or drafted, and anything the record had to infer. **Export > LUCAS Core > Model Record** saves the XML to a folder.

The Model Record output has one row:

| Column | What it tells you |
| --- | --- |
| Build result | The result the record describes. With several results among the dependencies, it describes the first and says so in the run log |
| Record (XML) | The record itself, `model-record-<id>.xml`. A release holds the same record as `model/model.xml` |
| USGS metadata parser (mp) | The errors and warnings mp found, or that mp did not run |
| Still placeholder or drafted | **placeholder**: a value only you can supply, such as the DOI or the contact's address. **drafted**: wording the stage wrote for you to review |
| What the record had to infer | Problems to look into: validation checks that did not pass, a dataset with no citation or a badly formed citation date, a state class with no definition, no states for the place keywords, or a Build too old to list the datasets it read. Blank when there are none |

Placeholders do not fail this stage, so you can run it at any point. It has no release status: only stage 17 enforces that everything is supplied.

To have records checked by mp, set **Metadata parser (mp)** on the project's **Data Sources** page, under Data Sources Home, to `mp.exe` (**Browse...**; **Download** opens USGS's page for it). The path is kept in the home folder's `settings.csv`, not in the library, because it belongs to this machine. Without it, the stages try the environment variable `LUCAS_MP` and then the PATH; if they find no mp the records are still written, and the output says mp did not run. An error from mp fails the stage.

![The Data Sources page of the Definitions project, with the Metadata parser (mp) row outlined: the path to mp.exe, greyed out here like the Data Sources Home above it, then Browse and Download](images/fig-B.11.png)

*Figure B.11. The path to mp.exe on the Data Sources page.*

### B.8 From the folder to a published release

1. Run a Draft and read the packet yourself. Fix what it finds.
2. Reserve the DOI through the USGS Science Data Portal, and get your IPDS number.
3. Fill in the DOI, IPDS number, methods citation, wording and people. Set the status to **Provisional**, choose a new empty folder, and run again. With everything supplied, the README no longer says DRAFT.
4. Send the folder to your data and metadata reviewers, with `review/`. Reconcile their comments, and rerun if anything changes.
5. After approval in IPDS, set the status to **Approved** if the release is final, and run once more into a new empty folder.
6. Upload the folder to ScienceBase by hand, without `review/`. Files over 500 MB need the cloud uploader rather than the form. Contact ScienceBase for a release over about 1 TB.

A data release that cites lucasCore should cite it as released software. Until lucasCore has a USGS software release with a DOI, the records cite its GitHub repository.

## Glossary

The words this guide uses, with the section that says more.

### SyncroSim and ST-Sim

| Term | Meaning |
| --- | --- |
| Library | One model's file (`.ssim`) with its folder of maps and other files (`.ssim.data`). It holds the projects, scenarios and results (section 1.2) |
| Project | The lists every scenario of a library shares: state classes, strata, stocks and flows. A new library has one, named Definitions (section 1.3) |
| Scenario | One set of inputs with the stages that run on them. Scenarios are edited; results are not |
| Result (result scenario) | The copy SyncroSim makes of a scenario when it runs, named with the time of the run and kept under the scenario's Results folder. It holds the inputs as run and everything the run wrote |
| Result ID | The number in square brackets before a result's name. Dependencies and several pages ask for it |
| Dependency | A result, or sometimes a scenario, that another scenario takes its data from. Where two dependencies hold the same page, the one listed first wins (chapter 2) |
| Pipeline | The stages a scenario runs, in order (General > Pipeline) |
| Package | An add-on to SyncroSim. This guide uses two: stsim (ST-Sim) and lucasCore (section 1.3) |
| ST-Sim | The state-and-transition simulation model that runs the land cover, transitions and carbon of every run |
| State class | What a cell is: a land cover class or a forest type group. lucasCore writes 89 of them, from NLCD land cover and FIA forest type groups |
| Transition | A change of a cell from one state class to another, or an event within a class: land-use change, harvest, fire, mortality |
| Stocks and flows | The carbon pools of a cell and the movements of carbon among them and to the atmosphere. lucasCore has 14 pools |
| Strata | The three sets of units ST-Sim reports by. Primary: the FIA ecodivisions. Secondary and tertiary: the sources chosen on Build Options, such as counties and federal lands (section 3.3) |
| Iteration | One repetition of a run. Iterations differ in the amounts of change drawn for them and in where the change falls (section 6.2) |
| Timestep | One year |
| Multiprocessing | Running several jobs at once. Set for the library (sections 1.4 and 5.3) |
| Run log | The text record of a run: what each stage read, chose and checked, and why a run stopped (section 4.3) |

### lucasCore

| Term | Meaning |
| --- | --- |
| Stage | One numbered step of lucasCore, 0 to 18. A scenario's pipeline lists the stages it runs (Appendix A) |
| Preparation scenario | A scenario that runs lucasCore stages and writes the inputs a model needs: the Build, the Projection Setup |
| Run | A scenario that is ST-Sim alone and takes every input from its dependencies: the historical run, each projection |
| Data Sources Home | The folder the Data Download fills and every stage reads the national datasets from (sections 1.5 and 1.6) |
| Data Download | The scenario (stage 15) that fetches the datasets for a study area into Data Sources Home, once per region |
| Region | A named folder of Data Sources Home holding the datasets clipped to one study area |
| Edition | One release of a source dataset. A library keeps reading the edition it first read until you change it (section 1.6.8) |
| Study area | The units the model covers, named on the Study Area page, or a boundary file of your own (section 3.2) |
| Build | The scenario (stages 0 to 8) that turns national data into what an ST-Sim run needs for one study area (chapter 3) |
| Build ensemble | A Build with other Builds beside it, each with one or more settings changed, to show how much the start of the model depends on those choices (section 3.11) |
| Growth curve | Merchantable volume and live-tree carbon by stand age, fitted to FIA for each ecodivision and forest type (section 3.5) |
| Spin-up stocks | The carbon each pool starts with, by class and age, which stage 4 makes before the model's first year |
| Climate multiplier | A yearly factor that raises or lowers growth and decay for the climate of that year. Stage 7 makes them for the historical years from PRISM, stage 11 for the projection years from LOCA2 (section 3.4) |
| Historical run | The ST-Sim run from the Build's start year to its end year, with the transitions the record shows (chapter 5) |
| Projection Setup | The scenario (stages 9 and 10) that prepares what projections need: how much of each transition, where it can go, and the starting maps (chapter 6) |
| Hand-over | The historical run's final state class, age and stock maps, which the Projection Setup makes the projection's start |
| Draw | One random pick. The Projection Setup draws whole historical years to set the amounts of change in each projection year and iteration. The Build can also draw FIA plots and climate responses |
| Suitability surface | A map of how likely each cell is to take a kind of change, fitted on the annual NLCD record. It guides where projected land-use change and harvest fall (section 6.4) |
| Climate future | One LOCA2 scenario, climate model and replicate. Each is a Projection Climate scenario (stage 11) of its own (section 7.1) |
| Projection | An ST-Sim run from the historical end year forward, on a Projection Climate result, a Projection Setup result and a Build result (chapter 7) |
| Tile | One piece of the study area that runs as a job of its own under spatial multiprocessing. The pieces are joined when the run ends (section 5.3) |
| Validation | The page where every stage lists its checks, each Pass or Fail (section 4.4) |
| Data Sources Used | The page where every stage lists the files it read |
| Model record | The FGDC metadata record of a Build, written by stages 16 and 17 (Appendix B) |
| Data release | The folder stage 17 writes for a USGS release: tables, maps, metadata records, a review packet and a backup of the library (Appendix B) |

### Abbreviations and data sources

| Name | What it is |
| --- | --- |
| C-CAP | NOAA Coastal Change Analysis Program land cover |
| CBM-CFS3 | Carbon Budget Model of the Canadian Forest Sector, the source of the turnover and decay rates |
| CDL | USDA Cropland Data Layer |
| CONUS | The conterminous United States |
| DOM | Dead organic matter: the dead wood, litter and soil pools |
| Ecodivision | An FIA ecological division. The ecodivisions are the primary strata |
| FGDC | Federal Geographic Data Committee, whose metadata standard (CSDGM) the records follow |
| FIA | USFS Forest Inventory and Analysis, the national forest plot network |
| FPA-FOD | Fire Program Analysis Fire-Occurrence Database |
| GAP status | The protection level of a parcel in PAD-US |
| gNATSGO | Gridded National Soil Survey Geographic Database, the source of soil carbon |
| HUC | Hydrologic unit code: a watershed |
| LANDFIRE | The interagency vegetation, fuel and disturbance maps |
| LCMS | USFS Landscape Change Monitoring System, the source of clearcut and partial harvest |
| LOCA2 | Localized Constructed Analogs, version 2: the downscaled climate projections |
| mp | The USGS metadata parser, which checks FGDC records |
| MTBS | Monitoring Trends in Burn Severity, the source of historical fire |
| NCCPI | National Commodity Crop Productivity Index |
| NLCD | National Land Cover Database. The annual NLCD is the land cover record the model is built on |
| NPP | Net primary productivity |
| PAD-US | Protected Areas Database of the United States |
| PRISM | The gridded historical climate of the United States from Oregon State University |
| Pyrome | A region with a similar fire regime. P26 is the Northern Sierra Nevada |
| Q10 | How much faster a dead pool decays when it is 10 degrees C warmer |
| RAP | Rangeland Analysis Platform |
| RCMAP | Rangeland Condition Monitoring Assessment and Projection |
| ScienceBase | The USGS repository where data releases are published |
| SSP | Shared Socioeconomic Pathway: a climate scenario, such as SSP2-4.5 |
| TreeMap | The USFS map that gives each forest pixel an FIA plot, and with it a forest type and stand age |
| WUI | Wildland-urban interface |
