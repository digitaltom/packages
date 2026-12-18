class ApplicationController < ActionController::Base
  allow_browser versions: :modern

  stale_when_importmap_changes

  private

  # The architecture to preselect: the chosen one, which a cookie remembers,
  # else the one of the browser, else x86_64, else the first of arches.
  def preferred_arch(arches, chosen = cookies[:arch])
    [ chosen, client_arch, "x86_64" ].find { arches.include?(it) } || arches.first
  end

  # ponytail: Chrome reports "Linux x86_64" on every Linux machine. Read the Sec-CH-UA-Arch client hint if ARM users get the wrong default.
  def client_arch
    request.user_agent.to_s[/\bLinux (\w+)/, 1]
  end
end
