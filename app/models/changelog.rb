# The changelog of one source RPM in one repository, from other.xml. All
# binary packages of a source RPM share its changelog, so a build finds it by
# its repo and source_rpm. RepositoryImport writes these documents.
class Changelog
  include Mongoid::Document

  field :repo, type: String
  field :source_rpm, type: String
  # [ { "author", "date", "text" } ], newest first. The repositories keep about the 20 newest entries.
  field :entries, type: Array, default: []

  index({ repo: 1, source_rpm: 1 }, unique: true)

  # { [ repo, source_rpm ] => Changelog } of these repositories and source RPMs, without empty changelogs.
  # With only, the changelogs hold only these fields.
  def self.by_source(repos, source_rpms, only: [])
    return {} if source_rpms.empty?

    where(:repo.in => repos.uniq, :source_rpm.in => source_rpms.uniq, :entries.ne => []).only(*only).index_by { [ it.repo, it.source_rpm ] }
  end
end
