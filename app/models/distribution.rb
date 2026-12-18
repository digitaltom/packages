# An openSUSE distribution, such as Tumbleweed or Leap 16.0. config/repositories.yml
# lists the distributions and their repositories. Builds store the key.
class Distribution
  include Mongoid::Document
  include Mongoid::Timestamps

  field :key, type: String
  field :name, type: String
  # The order of the distribution in config/repositories.yml.
  field :position, type: Integer, default: 0
  # The end of support from config/repositories.yml. It wins over the detected one.
  field :end_of_life, type: Date
  # The end of support that the release packages in the repositories declare.
  field :detected_end_of_life, type: Date

  has_many :repositories, foreign_key: :distro, primary_key: :key

  index({ key: 1 }, unique: true)

  validates :key, :name, presence: true

  scope :ordered, -> { order_by(position: 1) }

  def to_param = key

  # The last day of support, or nil for a rolling distribution such as Tumbleweed.
  def supported_until = end_of_life || detected_end_of_life

  def end_of_life? = supported_until.present? && supported_until < Date.current

  # Takes the end of support from the release build that rpm ranks highest,
  # over all repositories. A repository such as the Leap update repository
  # can publish a newer release package with a later date. When there are
  # several release packages (Leap and its non-oss add-on), the latest date wins.
  def detect_end_of_life!
    newest = {}
    repositories.flat_map(&:release_builds).each do |build|
      current = newest[build["name"]]
      newest[build["name"]] = build if current.nil? || RpmVersion.compare_evr(Repository.evr(build), Repository.evr(current)).positive?
    end
    set(detected_end_of_life: newest.values.map { Date.iso8601(it["end_of_life"]) }.max)
  end
end
