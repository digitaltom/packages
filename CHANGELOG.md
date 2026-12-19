# Changelog

This file lists the notable changes to the package catalog, newest first.

## 2026-12

- The catalog has openSUSE Slowroll and the devel:kubic project.
- A `/stats` page shows the totals of the catalog and the status of each repository.
- An Atom feed at `/updates.atom` lists the latest updates of the front page.
  The `distro` and `pkg` parameters limit it to one distribution or one package.
- Browsers can add the search as a search engine, through `/opensearch.xml`.
- The front page lists the new versions of Tumbleweed and the third-party repositories.
  For other distributions, it lists the patch advisories, with a filter by distribution.
- The import records the date of each version increase of a package.
- The catalog has openSUSE Leap 16.1, and NVIDIA, Tailscale and seven vendor repositories.
- The project is free software under the GNU Affero General Public License, version 3.
- The catalog syncs the repositories every 30 minutes, and Tumbleweed every 6 hours.
- The search results show as a list with a detail pane and an install command.
  If no official repository has the package, the command adds the devel repository.
- The catalog includes the Packman repositories and more OBS devel projects.
- CI builds the production image, and a restart of the Quadlet service deploys it.
- The repository pages link the OBS project and the signing key.
  The distribution pages link the website of the distribution.
- The site uses the openSUSE Geeko logo and has a web app manifest.
