class DistributionsController < ApplicationController
  def show
    @distribution = Distribution.find_by(key: params[:key])
    @package_count = Package.where("builds.distro" => @distribution.key).count
  end
end
