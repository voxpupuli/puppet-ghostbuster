# frozen_string_literal: true

require 'optparse'
require 'yaml'
require 'puppet-lint'

class PuppetGhostbuster
  # Select files and run an existing Ghostbuster check.
  class CLI
    # pattern come from the check files
    CHECKS = {
      'classes' => '**/manifests/**/*.pp',
      'defines' => '**/manifests/**/*.pp',
      'facts' => '**/lib/facter/**/*.rb',
      'files' => '**/files/**/*',
      'functions' => '**/lib/puppet/parser/functions/*.rb',
      'hiera_files' => '**/*.{yaml,yml,eyaml}',
      'templates' => '**/templates/**/*.{erb,epp}',
      'types' => '**/lib/puppet/type/*.rb',
    }.freeze

    def run(args)
      options = {}

      OptionParser.new do |opts|
        opts.banner = 'Usage: ghostbuster --check NAME --data-dir DIR [--hiera-file FILE]'
        opts.on('--check NAME', CHECKS.keys, "Check to run: #{CHECKS.keys.join(', ')}") { |check| options[:check] = check }
        opts.on('--hiera-file FILE', 'Hiera configuration (overrides HIERA_YAML_PATH)') { |file| options[:hiera_file] = file }
        opts.on('--data-dir DIR', 'Hiera data directory or Puppet environment root') { |dir| options[:data_dir] = dir }
        opts.on('--exclude PATTERN', 'Exclude paths relative to --data-dir matching this regexp') { |pattern| options[:exclude] = Regexp.new(pattern) }
        opts.on('-h', '--help', 'Show this help') do
          puts opts
          return 0
        end
      end.parse!(args)

      raise OptionParser::InvalidArgument, args.join(' ') unless args.empty?
      raise OptionParser::MissingArgument, '--check' unless options[:check]
      raise OptionParser::MissingArgument, '--data-dir' unless options[:data_dir]

      data_dir = File.expand_path(options[:data_dir])
      raise ArgumentError, "Not a directory: #{data_dir}" unless File.directory?(data_dir)

      configure_hiera(options[:hiera_file]) if options[:check] == 'hiera_files'

      files = Dir.glob(CHECKS.fetch(options[:check]), File::FNM_DOTMATCH, base: data_dir)
                 .select { |file| File.file?(File.join(data_dir, file)) }.sort
      files.reject! { |file| options[:exclude].match?(file) } if options[:exclude]
      raise ArgumentError, "No files for #{options[:check]} found in #{data_dir}" if files.empty?

      # Preserve Hiera datadir prefixes; other checks expect paths relative to the environment root starting with './'.
      files = files.map { |file| (options[:check] == 'hiera_files') ? File.join(data_dir, file) : "./#{file}" }

      # Allow the file check through puppet-lint's YAML filter so YAML assets are not skipped.
      enable_yaml_assets if options[:check] == 'files'

      linter = PuppetLint::Bin.new([
                                     '--no-config',
                                     '--only-checks',
                                     "ghostbuster_#{options[:check]}",
                                     '--with-filename',
                                     '--fail-on-warnings',
                                     *files,
                                   ])
      return linter.run if options[:check] == 'hiera_files'

      run_in_environment(linter, data_dir)
    rescue OptionParser::ParseError, ArgumentError, RegexpError, SystemCallError, Psych::Exception => e
      warn "ghostbuster: #{e.message}"
      1
    end

    private

    def run_in_environment(linter, root)
      previous_root = PuppetLint.configuration.ghostbuster_environment_root
      PuppetLint.configuration.ghostbuster_environment_root = root
      Dir.chdir(root) { linter.run }
    ensure
      PuppetLint.configuration.ghostbuster_environment_root = previous_root
    end

    def configure_hiera(file)
      hiera_file = file || ENV.fetch('HIERA_YAML_PATH', nil) ||
                   ['hiera.yaml', '/etc/puppetlabs/puppet/hiera.yaml'].find { |path| File.file?(path) }
      raise ArgumentError, 'No Hiera configuration found; use --hiera-file' unless hiera_file

      hiera_file = File.expand_path(hiera_file)
      raise ArgumentError, "Not a readable Hiera configuration file: #{hiera_file}" unless File.file?(hiera_file) && File.readable?(hiera_file)

      # Environment variable witch is used from puppet-lint
      ENV['HIERA_YAML_PATH'] = hiera_file
    end

    # Allow the file check to inspect YAML assets by replacing puppet-lint's frozen allowlist without duplicates.
    def enable_yaml_assets
      return unless PuppetLint::Checks.const_defined?(:YAML_COMPATIBLE_CHECKS, false)

      # union creates a new array and prevents duplicate entries, even when this method is called multiple times.
      checks = PuppetLint::Checks::YAML_COMPATIBLE_CHECKS.union([:ghostbuster_files])

      PuppetLint::Checks.send(:remove_const, :YAML_COMPATIBLE_CHECKS)
      PuppetLint::Checks.const_set(:YAML_COMPATIBLE_CHECKS, checks.freeze)
    end
  end
end
