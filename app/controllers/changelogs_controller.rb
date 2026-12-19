# The entries of one changelog. The changelog toggles of the landing page and
# the advisory page load them into a lazy Turbo Frame when they open.
class ChangelogsController < ApplicationController
  def show
    @changelog = Changelog.find(params[:id])
  end
end
