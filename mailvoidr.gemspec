require_relative "lib/mailvoidr/version"

Gem::Specification.new do |spec|
  spec.name = "mailvoidr"
  spec.version = Mailvoidr::VERSION
  spec.authors = ["Mailvoidr"]
  spec.summary = "Official Mailvoidr SDK for Ruby."
  spec.description = "Send email, test in the sandbox, and manage audiences and campaigns with Mailvoidr."
  spec.homepage = "https://mailvoidr.com"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.0"

  spec.metadata = {
    "documentation_uri" => "https://mailvoidr.com/docs",
    "source_code_uri" => "https://github.com/mailvoidr/ruby",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*.rb"] + %w[README.md LICENSE]
  spec.require_paths = ["lib"]

  spec.add_development_dependency "minitest", ">= 5.0"
  spec.add_development_dependency "rake", ">= 13.0"
end
