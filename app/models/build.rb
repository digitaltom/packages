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
  # Path of the RPM file below the URL of the repository.
  field :location, type: String
  # Digest of the repository data for this package. See RepositoryImport.
  field :digest, type: String

  def version_release
    "#{version}-#{release}"
  end

  # [ epoch, version, release ], for RpmVersion.compare_evr.
  def evr = [ epoch, version, release ]

  # As in PackageSearch, an architecture also matches noarch. nil matches all.
  def matches?(distro, arch)
    (!distro || self.distro == distro) && (!arch || [ arch, "noarch" ].include?(self.arch))
  end

  # repository: the Repository of this build, or nil if it is gone.
  def download_url(repository)
    "#{repository.public_url}/#{location}" if repository && location
  end
end
