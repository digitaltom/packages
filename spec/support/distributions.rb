module DistributionHelper
  def distribution(key)
    Distribution.find_or_create_by!(key:) { it.name = "openSUSE #{key.titleize}" }
  end
end

RSpec.configure { it.include DistributionHelper }
