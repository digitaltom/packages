# One document per package name. RepositoryImport writes these documents with
# bulk writes, which skip Mongoid callbacks and validations.
class Package
  include Mongoid::Document
  include Mongoid::Timestamps

  field :name, type: String
  field :name_key, type: String
  field :name_tokens, type: Array, default: []
  field :summary, type: String
  field :description, type: String
  field :license, type: String
  field :url, type: String
  # RPM group, such as Productivity/Editors/Vi.
  field :group, type: String
  # From susedata.xml. Only the SLE repositories have keywords, such as support_l3.
  field :keywords, type: Array
  # AppStream data of an application, from appdata.xml: { "id", "name",
  # "summary", "description" (HTML), "categories", "keywords", "screenshots"
  # (image URLs), "icon" (Base64 PNG, 64 by 64 pixels) }. Each key only if the data has it.
  field :app, type: Hash
  # Priority of the repository that supplied the metadata above.
  field :metadata_priority, type: Integer

  embeds_many :builds

  index({ name_key: 1 }, unique: true)
  index({ name_tokens: 1 })
  index({ "builds.repo" => 1 })
  index({ "builds.distro" => 1, "builds.arch" => 1 })
  index({ "builds.arch" => 1 })
  index({ name: "text", summary: "text" }, weights: { name: 10, summary: 2 }, name: "package_text")

  before_validation do
    self.name_key = self.class.key_for(name)
    self.name_tokens = self.class.tokens_for(name)
  end

  def self.key_for(name)
    name.to_s.downcase
  end

  def self.named(name) = find_by(name_key: key_for(name))

  # { key => Repository } of the repositories with builds of this package.
  def repositories = Repository.where(:key.in => builds.map(&:repo).uniq).index_by(&:key)

  # The parts of the name, split on - _ . +, and every suffix of each part
  # with at least 3 characters, so that a search for "office" finds
  # "libreoffice".
  def self.tokens_for(name)
    key_for(name).split(/[-_.+]/).reject(&:empty?).flat_map do |part|
      (0..[ part.length - 3, 0 ].max).map { part[it..] }
    end.uniq
  end

  def to_param = name

  def distros
    builds.map(&:distro).uniq.sort
  end
end
