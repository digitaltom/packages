# Package search on MongoDB's built-in indexes (phase 1 of the design).
# Results rank in this order: exact name, name prefix, match inside the name
# (name_tokens), a file of a build, then the $text score over name and
# summary. An empty query returns all packages that match the filters, in the
# order of their names.
class PackageSearch
  PER_PAGE = 20
  MAX_PER_PAGE = 100
  MAX_QUERY_LENGTH = 100
  # ponytail: each of the four queries returns at most this many names, so total stops at 4 x CANDIDATES. Move to $search (phase 2) for exact counts.
  CANDIDATES = 500
  # A query without a slash finds the commands of that name in these directories.
  # ponytail: misses commands in other bin directories, such as /usr/lib/foo/bin, because the import keeps only these (see Repodata). Store and match the file names alone if users miss them.
  BIN_DIRS = %w[/usr/bin /usr/sbin /bin /sbin].freeze
  # A path query that leads only into one of these, such as /usr/b while the user types, matches most packages.
  TOP_DIRS = [ *BIN_DIRS, "/etc", "/usr" ].map { "#{it}/" }.freeze

  Result = Data.define(:packages, :total, :page, :per_page)
  # The fields that the API shows. The home page loads fewer.
  FIELDS = %i[name name_key summary builds].freeze

  attr_reader :query

  def initialize(query, distro: nil, arch: nil, page: 1, per_page: PER_PAGE, fields: FIELDS)
    @fields = fields
    @query = self.class.clean(query)
    @distro = distro.to_s.presence
    @arch = arch.to_s.presence
    @page = [ page.to_i, 1 ].max
    @per_page = per_page.to_i.clamp(1, MAX_PER_PAGE)
  end

  def call
    return all_packages if @query.empty?

    keys = ranked_keys
    page_keys = keys.slice(offset, @per_page) || []
    by_key = Package.where(:name_key.in => page_keys).only(*@fields).index_by(&:name_key)
    Result.new(packages: page_keys.filter_map { by_key[it] }, total: keys.size, page: @page, per_page: @per_page)
  end

  # The query as the search uses it: without outer spaces, and cut to MAX_QUERY_LENGTH.
  def self.clean(query) = query.to_s.strip.first(MAX_QUERY_LENGTH)

  def self.rank(query_key, prefix_keys, token_keys, text_keys)
    by_length = ->(key) { [ key == query_key ? 0 : 1, key.length, key ] }
    (prefix_keys.sort_by(&by_length) + token_keys.sort_by(&by_length) + text_keys).uniq
  end

  private

  def all_packages
    packages = Package.where(build_filter)
    # Without filters, the count comes from the collection metadata, not a scan.
    total = build_filter.empty? ? Package.estimated_count : packages.count
    Result.new(packages: packages.order_by(name_key: 1).only(*@fields).skip(offset).limit(@per_page).to_a,
      total:, page: @page, per_page: @per_page)
  end

  def offset = (@page - 1) * @per_page

  def ranked_keys
    key = Package.key_for(@query)
    tokens = key.split(/[\s\-_.+]+/).reject(&:empty?)
    prefix = name_keys(name_key: /\A#{Regexp.escape(key)}/)
    token = tokens.empty? ? [] : name_keys(name_tokens: { "$all" => tokens.map { /\A#{Regexp.escape(it)}/ } })
    self.class.rank(key, prefix, token, file_keys + text_keys)
  end

  # The packages with a build that has a file that starts with the query, such
  # as /etc/ssh/, if it starts with a slash. Else those with a command of that
  # name, in the case of the query or in lowercase, such as rg for ripgrep.
  def file_keys
    return name_keys({}, { "$in" => BIN_DIRS.product([ @query, @query.downcase ]).map { it.join("/") } }) unless @query.start_with?("/")
    return [] if TOP_DIRS.any? { it.start_with?(@query) }

    name_keys({}, /\A#{Regexp.escape(@query)}/)
  end

  def name_keys(filter, files = nil)
    Package.collection.find(filter.merge(build_filter(files))).projection(name_key: 1)
      .sort(name_key: 1).limit(CANDIDATES).map { it["name_key"] }
  end

  # Packages with the same score come in the order of their names, so that each search returns the same order.
  def text_keys
    score = { "$meta" => "textScore" }
    Package.collection.find({ "$text" => { "$search" => @query } }.merge(build_filter))
      .projection(name_key: 1, score:).sort(score:, name_key: 1).limit(CANDIDATES).map { it["name_key"] }
  end

  # With files, the same build must also have a file that matches it.
  def build_filter(files = nil)
    conditions = {}
    conditions["files"] = files if files
    conditions["distro"] = @distro if @distro
    conditions["arch"] = { "$in" => [ @arch, "noarch" ] } if @arch
    conditions.empty? ? {} : { "builds" => { "$elemMatch" => conditions } }
  end
end
