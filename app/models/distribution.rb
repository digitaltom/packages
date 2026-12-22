# An openSUSE distribution, such as Tumbleweed or Leap 16.0. config/repositories.yml
# lists the distributions and their repositories. Builds store the key.
class Distribution
  include Mongoid::Document
  include Mongoid::Timestamps

  # The key of "any openSUSE": the third-party repositories that serve every distribution. It is no distribution itself.
  ANY = "any".freeze

  field :key, type: String
  field :name, type: String
  # The web page of the distribution, from config/repositories.yml.
  field :url, type: String
  # The order of the distribution in config/repositories.yml.
  field :position, type: Integer, default: 0
  # The end of support from config/repositories.yml. It wins over the detected one.
  field :end_of_life, type: Date
  # The end of support that the release packages in the repositories declare.
  field :detected_end_of_life, type: Date
  # A rolling release, such as Tumbleweed, from config/repositories.yml. It has no end of support.
  field :rolling, type: Boolean, default: false

  has_many :repositories, foreign_key: :distro, primary_key: :key

  index({ key: 1 }, unique: true)

  validates :key, :name, presence: true

  scope :ordered, -> { order_by(position: 1) }

  def to_param = key

  def shared? = key == ANY

  # The last day of support, or nil for a rolling release.
  def supported_until = (end_of_life || detected_end_of_life unless rolling?)

  def end_of_life? = supported_until.present? && supported_until < Date.current

  # "supported until 2027-11-30", or "end of life 2027-11-30" after that day.
  # "rolling release" for a rolling release, nil for a distribution without a date.
  def support_label
    return "rolling release" if rolling?

    date = supported_until or return
    "#{end_of_life? ? "end of life" : "supported until"} #{date.iso8601}"
  end

  # Takes the end of support from the release build that rpm ranks highest,
  # over all repositories. A repository such as the Leap update repository
  # can publish a newer release package with a later date. When there are
  # several release packages (Leap and its non-oss add-on), the latest date wins.
  def detect_end_of_life!
    newest = repositories.flat_map(&:release_builds).group_by { it["name"] }.values.map do |builds|
      builds.max { |a, b| RpmVersion.compare_evr(Repository.evr(a), Repository.evr(b)) }
    end
    set(detected_end_of_life: newest.map { Date.iso8601(it["end_of_life"]) }.max)
  end
end
