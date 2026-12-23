class PackagesController < ApplicationController
  # How many patch advisories the page lists, newest first.
  LATEST_ADVISORIES = 5

  def show
    @package = Package.named(params[:name])
    @distributions = Distribution.ordered.index_by(&:key)
    order = @distributions.keys
    builds = @package.builds.sort_by { [ order.index(it.distro) || order.size, it.repo ] }
    @repositories = @package.repositories
    @advisories = Advisory.latest(LATEST_ADVISORIES, @repositories.keys, name: @package.name)
    @config, @programs = @package.config_and_programs
    @distro = params[:distro].to_s.presence
    @arches = builds.map(&:arch).uniq.sort
    # The search links here with its filters. Its architecture filter also
    # matches noarch, so the package can lack builds of the selected
    # architecture. Then the page shows all architectures.
    @arch = params[:arch].to_s.presence_in(@arches)
    @distros = [ *builds.map(&:distro), @distro ].compact.uniq
    builds = builds.select { it.matches?(@distro, @arch) }
    # [ [ distro, [ [ repo, versions ] ] ] ], in the order of the distributions.
    # Each version holds the builds of one epoch, version and release, one per
    # architecture. The newest version, in the order of rpm, comes first.
    @groups = builds.group_by(&:distro).map do |distro, distro_builds|
      [ distro, distro_builds.group_by(&:repo).map { |repo, repo_builds| [ repo, versions(repo_builds) ] } ]
    end
    # The changelogs of the newest versions, without their entries: the page loads them when the toggle opens.
    latest = @groups.flat_map { |_, repositories| repositories.map { |_, versions| versions.first.first } }
    @changelogs = Changelog.by_source(latest.map(&:repo), latest.filter_map(&:source_rpm), only: %i[repo source_rpm])
  end

  private

  def versions(builds)
    builds.group_by(&:evr).values.sort { |a, b| RpmVersion.compare_evr(b.first.evr, a.first.evr) }
  end
end
