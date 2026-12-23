# One binary package build of a package in one repository and architecture.
class Build
  include Mongoid::Document

  embedded_in :package

  # The exact RPM name. It can differ in case from the package name.
  field :name, type: String
  field :repo, type: String
  field :distro, type: String
  field :arch, type: String
  field :epoch, type: Integer, default: 0
  field :version, type: String
  field :release, type: String
  field :tier, type: String
  field :build_time, type: Time
  # When the import saw the newest version of the package go up in this
  # repository. A rebuild keeps it. nil until the first version update.
  field :version_changed_at, type: Time
  # Path of the RPM file below the URL of the repository.
  field :location, type: String
  # Digest of the repository data for this package. See RepositoryImport.
  field :digest, type: String
  # Checksum of the RPM file, as hex, and its type, such as sha256. It
  # identifies the RPM in the other metadata files (pkgid).
  field :checksum, type: String
  field :checksum_type, type: String
  # File name of the source RPM that the build comes from, such as
  # vim-9.1.2-1.1.src.rpm. All binary packages of one source build share it.
  field :source_rpm, type: String
  field :vendor, type: String
  # Bytes of the RPM file, and bytes after the install.
  field :package_size, type: Integer
  field :installed_size, type: Integer
  # The files in /etc and in the bin directories that primary.xml lists (see Repodata).
  field :files, type: Array, default: []

  def version_release
    "#{version}-#{release}"
  end

  # The name of the source package, such as vim for vim-9.1.2-1.1.src.rpm, or nil.
  def source_name = source_rpm&.delete_suffix(".src.rpm")&.sub(/-[^-]+-[^-]+\z/, "")

  # [ epoch, version, release ], for RpmVersion.compare_evr.
  def evr = [ epoch, version, release ]

  # As in PackageSearch, an architecture also matches noarch. nil matches all.
  def matches?(distro, arch)
    (!distro || self.distro == distro) && (!arch || [ arch, "noarch" ].include?(self.arch))
  end

  # The page of the source package on build.opensuse.org, only for openSUSE:Factory
  # and the devel projects, else nil. The other projects, such as those of Leap,
  # often take the source from another project. repository: as for download_url.
  # ponytail: the source RPM has the name of the spec file. For about 5 % of the packages, OBS has
  # another package name, such as ImageMagick for ImageMagick-config_limited, and the page does not exist.
  # Only a list of the packages from the OBS API can tell.
  def obs_url(repository)
    return unless source_name && repository && (repository.project == "openSUSE:Factory" || repository.tier == "devel")

    "https://build.opensuse.org/package/show/#{repository.project}/#{source_name}"
  end

  # The changelog of the source RPM of this build, or nil.
  def changelog = (Changelog.where(repo:, source_rpm:).first if source_rpm)

  # The advisories of the repository that released this package, newest first.
  # Only the fields that the detail pane shows.
  def advisories
    Advisory.where(repo:, "packages.name" => name).order(issued_at: :desc)
      .only(:advisory_id, :severity, :issued_at, :title, :references)
  end

  # repository: the Repository of this build, or nil if it is gone.
  def download_url(repository)
    "#{repository.public_url}/#{location}" if repository && location
  end
end
