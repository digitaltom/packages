# One advisory with its text and changelog. The landing page loads only the
# text, into a lazy Turbo Frame when its toggle opens.
class AdvisoriesController < ApplicationController
  def show
    # An update of a big source package, such as the kernel, lists hundreds of packages. The page needs the first.
    @advisory = Advisory.only(:repo, :advisory_id, :severity, :title, :description, :issued_at, :references, :packages)
      .slice(packages: 1).find(params[:id])
    return render partial: "text" if turbo_frame_request?

    @distribution = Repository.where(key: @advisory.repo).first&.distribution
    @changelog = Advisory.changelogs([ @advisory ])[@advisory]
  end
end
