# Packages

This is a minimal version of software.opensuse.org. You can use it to search and browse openSUSE packages.

# Development

## Requirements

- Ruby 4.0.10
- MongoDB 8.0, as a replica set
- Redis, for Sidekiq and the production cache
- Google Chrome or Chromium, for the system specs

## Start the application

1. Start MongoDB and Redis: `docker compose up -d`
2. Install the gems, create the MongoDB indexes, add the repositories, and start the web server: `bin/setup`
3. In a second terminal, start the background worker: `bundle exec sidekiq`
4. Open http://localhost:3000. The page searches the catalog and shows the status of each repository.

## Fill the catalog

The file `config/repositories.yml` lists the distributions and the repositories of each distribution. To add them to the database, run `bin/rails db:seed`. `bin/setup` does this for you. After you change the file, run `bin/rails db:seed` again. The task also deletes the distributions and repositories that the file no longer lists, with their builds.

The file lists the OBS devel projects once, in `devel_projects`. Each distribution can list repository names in `devel_repositories`. The seed asks the download server which of these names each project publishes, and adds the first one that exists. Thus `bin/rails db:seed` needs access to downloadcontent.opensuse.org. If a request fails, the seed stops before it changes the database. If a devel project starts to build for a distribution, run `bin/rails db:seed` again to add it.

Sidekiq runs `SyncRepositoriesJob` every 10 minutes. The job queues one import for each repository in the database. It does not read `config/repositories.yml`.


To import all repositories at once, without Sidekiq, run `bin/rails catalog:sync`. To import repositories that did not change, run `FORCE=1 bin/rails catalog:sync`. To import only some repositories, give their keys, for example `bin/rails "catalog:sync[tumbleweed-oss,leap-16.0-oss]"`.

To see the result of the last import of each repository, run `bin/rails catalog:status`.

To list the devel projects of the packages in openSUSE:Factory, run `bin/rails obs:devel_projects`. To use another OBS project, give its name, for example `bin/rails "obs:devel_projects[openSUSE:Leap:16.0]"`. The task needs `OBS_USERNAME` and `OBS_PASSWORD`.

## How an import works

1. The import downloads `repodata/repomd.xml`. If its checksum did not change since the last successful import, the import stops.
2. The import downloads `primary.xml` and reads it during the download. When the download ends, the import makes sure that the checksum matches `repomd.xml`.
3. The import keeps every build of each package: each version and each architecture. It skips source packages. Before it parses, it removes the lines with dependencies, which the catalog does not use. Some repositories, such as Leap 16.0 oss, keep their old updates, so a package can have many versions.
4. If the repository publishes them, the import downloads `susedata.xml` (keywords), `appdata.xml` (AppStream data of applications) and `appdata-icons.tar.gz`, and adds their data to the packages. It downloads each file completely and makes sure that its checksum matches before it reads the file.
5. The import compares a digest of each package with the digest that the catalog stores for this repository. It writes only the new and changed packages. Each write replaces the builds of this repository in that package document.
6. The import removes the builds of packages that the repository no longer contains, and deletes packages that have no builds left.
7. The import stores the changelog of each source RPM from `other.xml` in the `changelogs` collection. All binary packages of one source RPM share its changelog. The import downloads `other.xml` only when the repository has new source RPMs.
8. The import replaces the advisories of the repository with those of `updateinfo.xml`, in the `advisories` collection. Only update repositories publish this file.

If steps 7 or 8 fail, the packages are already written. The repository then has the status failed, and the next sync imports it again.

The repository data that the catalog stores:

| Data | Source | Where |
| --- | --- | --- |
| Source RPM, vendor, checksum, package size, installed size | `primary.xml` | Each build |
| Files in `/etc` and in bin directories | `primary.xml` | Each build |
| RPM group | `primary.xml` | Package |
| Keywords | `susedata.xml`. Only the SLE BCI repositories have them, as support levels such as `support_l3`. | Package |
| AppStream name, summary, description, categories, keywords, screenshots, icon | `appdata.xml`, `appdata-icons.tar.gz` | Package |
| Changelog, about the 20 newest entries | `other.xml` | `changelogs` collection |
| Advisories with CVEs, bug references and severity | `updateinfo.xml` | `advisories` collection |
| Signing key, with its fingerprint and expiry on the repository page | `repomd.xml.key` | Repository |

The repository with the highest priority supplies the package data, as it supplies the summary. A repository without AppStream data or keywords, such as an update repository, keeps those of the other repositories.

After an update that stores new data, run `FORCE=1 bin/rails catalog:sync` once. Without it, the catalog reads the new data only from repositories that change.

Packages whose names differ only in case, such as `texlive-IEEEtran` and `texlive-ieeetran`, share one catalog entry. Each build keeps its exact RPM name.

## JSON API

All responses are JSON and can be cached for 5 minutes.

| Request | Result |
| --- | --- |
| `GET /api/v1/packages?q=vim` | Packages that match the query. Optional: `distro`, `arch`, `page`, `per_page` (at most 100). Without `q`, all packages that match the filters, in name order. |
| `GET /api/v1/packages/vim` | One package with its builds, or 404. |

The search ranks the results in this order: the exact name, names that start with the query, names that contain the query, and then matches in the summary.

## Run the specs

Start MongoDB first. Then run `bundle exec rspec`. To see the browser during the system specs, run `HEADLESS=false bundle exec rspec`.

## Configuration

The app reads its configuration from environment variables. It does not use Rails encrypted credentials.

In development and test, dotenv loads the variables from `.env`. If you need other values than the defaults, copy `.env.example` to `.env` and change them.

| Variable | Purpose | Default |
| --- | --- | --- |
| `MONGODB_URI` | Database in development and production | `mongodb://localhost:27017/packages_<environment>` |
| `REDIS_URL` | Sidekiq and the production cache | `redis://localhost:6379/1` |
| `SECRET_KEY_BASE` | Signs and encrypts cookies, required in production | None |
| `OBS_USERNAME`, `OBS_PASSWORD` | Login for the OBS API, only for `bin/rails obs:devel_projects` | None |
| `OBS_API_URL` | OBS API for `bin/rails obs:devel_projects` | `https://api.opensuse.org` |

The list of distributions and repositories is in `config/repositories.yml`. The order of the distributions in this file is their order on the pages.

The pages show the last day of support of each distribution, or "end of life" after that day. The sync reads the date from the release package of the distribution, such as `openSUSE-release` or `Leap-release`, which declares it as `product-endoflife()`. If the repositories hold several builds of the release package, the build that rpm ranks highest wins. Tumbleweed and the SLE BCI repositories declare no date. To set or correct the date of a distribution, add `end_of_life: "2027-11-30"` to it in `config/repositories.yml` and run `bin/rails db:seed`.

## Production

To build the Docker image and run it in production, read [deploy/README.md](deploy/README.md).
