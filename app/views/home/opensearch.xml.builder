# The OpenSearch description: https://github.com/dewitt/opensearch
xml.instruct!
xml.OpenSearchDescription(xmlns: "http://a9.com/-/spec/opensearch/1.1/") do
  xml.ShortName "openSUSE packages"
  xml.Description "Search the packages of openSUSE and SUSE Linux Enterprise."
  xml.InputEncoding "UTF-8"
  xml.Image "#{request.base_url}/icon.png", width: 192, height: 192, type: "image/png"
  xml.Url type: "text/html", method: "get", template: "#{root_url}?q={searchTerms}"
end
