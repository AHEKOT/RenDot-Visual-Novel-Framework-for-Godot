# RenDot Site

The [GitHub Actions workflow](../../.github/workflows/documentation.yml) deploys the [playable homepage](index.html) and the [interactive handbook](../README.md) together in one App Service ZIP. A push to `main` that changes the site or handbook under `documentations/` starts a run.

The site opens at `/`. The **Documentation** link opens `/docs/`. A direct visit to `/docs` redirects to `/docs/` so the browser resolves the reader’s relative asset paths correctly. Links to lessons such as `/docs#start/first` keep their destination.

To refresh the download and generated API pages after an addon-only update, run **Actions → RenDot Site → Run workflow** on `main`.

The download is a Git archive of `addons/rendot/` at the site build’s commit. The filename and version come from that commit’s `plugin.cfg`. The ZIP installs in Godot and contains no website or documentation files.

The [Godot Engine logo](https://godotengine.org/press/) © 2017 Andrea Calabró is used unchanged under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

## Homepage story

[The Runaway Star](intro/intro.rds) runs in RenDot. The [Godot scene](intro/intro.gd) reads the story, sets the cameras and applies the filters. The [web controls](story.js) send choices and pointer positions back to the game. The homepage uses the handbook’s WebAssembly engine with its own `intro.pck`. Opening the page does not download the full handbook game.

After the first local build, run these commands from `documentations/` to update the homepage. Stop the preview server first. Skip the first command for HTML, CSS or JavaScript changes alone.

```sh
python3 tools/pack.py --intro --godot "$GODOT"
node site/assemble.mjs
npm ci --prefix dist/app --omit=dev --ignore-scripts
RENDOT_BIND=127.0.0.1 node dist/app/server.mjs
```

## Versioning

The handbook starts at **0.1.0** in [package.json](../package.json). From `documentations/`, use `npm version minor --no-git-tag-version` or `npm version patch --no-git-tag-version` when a new editorial edition is due. Keep the lockfile with it.

Every Actions build adds the run number and attempt, for example `0.1.0+42.1`. The version appears in the reader and artifact name. `/docs/version.json` also records the source commit. The site serves the current build. To roll back, restore the previous documentation sources on `main` and let the workflow build a new revision.

The workflow has read-only repository access. It creates no Git tags, commits or GitHub Releases. The [archive rules](../../.gitattributes) keep the site and workflow out of the Godot addon package.

## Azure resources and cost

| Resource | Configuration |
| --- | --- |
| Resource group | `MiuProject` in East US, prepared for group-scoped access |
| App Service plan | `miuproject-linux`, one Basic B1 Linux worker |
| Web App | `rendot-site-<suffix>`, tagged `displayName=RenDot Site` |
| Runtime | Node.js 24 LTS, HTTPS only, FTP and basic publishing credentials disabled |

[Azure site names](https://learn.microsoft.com/azure/azure-resource-manager/management/resource-name-rules#microsoftweb) are DNS names. [Bicep](azure.bicep) derives a stable suffix from the resource group ID. Repeat runs reconcile the same resources in incremental mode. Check for an existing plan named `miuproject-linux` before first use.

The [East US Linux B1 retail rate](https://prices.azure.com/api/retail/prices?$filter=serviceName%20eq%20%27Azure%20App%20Service%27%20and%20armRegionName%20eq%20%27eastus%27%20and%20skuName%20eq%20%27B1%27%20and%20priceType%20eq%20%27Consumption%27) checked on 2026-12-29 was **$0.017/hour**, about **$12.65 for 744 hours**. The plan runs continuously. Review [App Service prices](https://azure.microsoft.com/pricing/details/app-service/linux/) and [outbound bandwidth](https://azure.microsoft.com/pricing/details/bandwidth/) before activation. The $50 target is a planning limit. Traffic, taxes and unrelated resources can increase the bill.

## One-time access setup

1. Create the GitHub environment `rendot-site` under **Settings → Environments**. Restrict deployments to `main`.
2. In Microsoft Entra, create a dedicated application and add a [federated credential for GitHub Actions](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-azure). Use the following values for this repository with [GitHub's immutable subject format](https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims). If you use another repository or a custom subject, match its actual claim.

   | Field | Value |
   | --- | --- |
   | Issuer | `https://token.actions.githubusercontent.com` |
   | Audience | `api://AzureADTokenExchange` |
   | Subject | `repo:AHEKOT@119136212/RenDot-Visual-Novel-Framework-for-Godot@1516359035:environment:rendot-site` |

3. Register `Microsoft.Web` in the intended subscription. Create the empty `MiuProject` resource group in East US and assign **Web Plan Contributor** and **Website Contributor** to the service principal at that group’s scope. The workflow reuses the group and provisions the plan and site. This configuration grants no subscription-wide role.
4. Under **Settings → Environments → rendot-site → Environment secrets**, save `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID`. Use the application client ID, directory tenant ID and target subscription ID. OIDC requires no client password or publish profile.

## Delivery

The build job verifies the Godot downloads, runs the example probe and reference checks, opens the homepage story and checks both routes to the handbook in Chrome, and compiles Bicep locally. GitHub retains the ZIP, ARM template and version manifest together for one day. Only the deployment job can request an Azure token. It deploys the tested, read-only ZIP, compares the public homepage, handbook and version with the build, checks the story pack and WebAssembly responses, then links the site in the run summary.

## Local build

Use Node.js 24, Python 3.12 or later, Google Chrome, Godot 4.8 stable and its matching single-threaded Web release template. Set `GODOT` and `WEB_TEMPLATE` to absolute paths. Run from `documentations/`.

```sh
bash site/package.sh
RENDOT_BIND=127.0.0.1 node dist/app/server.mjs
```

Open [the project page](http://127.0.0.1:8147/) or [the handbook](http://127.0.0.1:8147/docs). The script produces `dist/site.zip` locally and needs no Azure account.
