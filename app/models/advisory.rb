# A security or bug fix advisory of one repository, from updateinfo.xml.
# RepositoryImport writes these documents.
class Advisory
  include Mongoid::Document

  field :repo, type: String
  # Such as openSUSE-SU-2024:0123-1.
  field :advisory_id, type: String
  # security, recommended, optional or feature.
  field :type, type: String
  # low, moderate, important or critical. Not every advisory has one.
  field :severity, type: String
  field :title, type: String
  field :description, type: String
  field :issued_at, type: Time
  # [ { "type" (cve or bugzilla), "id", "href", "title" } ]
  field :references, type: Array, default: []
  # The binary packages that the advisory released: [ { "name", "epoch", "version", "release", "arch" } ]
  field :packages, type: Array, default: []

  index({ repo: 1, advisory_id: 1 }, unique: true)
  # For Build#advisories.
  index({ "packages.name" => 1, repo: 1, issued_at: -1 })
end
