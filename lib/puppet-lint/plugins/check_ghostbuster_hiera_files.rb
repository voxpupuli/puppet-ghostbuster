class PuppetLint::Checks
  # puppet-lint 5.1 filters YAML checks through a frozen allowlist.
  if const_defined?(:YAML_COMPATIBLE_CHECKS, false)
    yaml_checks = const_get(:YAML_COMPATIBLE_CHECKS)
    remove_const(:YAML_COMPATIBLE_CHECKS)
    const_set(:YAML_COMPATIBLE_CHECKS, (yaml_checks | [:ghostbuster_hiera_files]).freeze)
  end

  def load_data(path, content)
    lexer = PuppetLint::Lexer.new
    PuppetLint::Data.path = path
    begin
      PuppetLint::Data.manifest_lines = content.split("\n", -1)
      PuppetLint::Data.tokens = lexer.tokenise(content)
      PuppetLint::Data.parse_control_comments
    rescue StandardError
      PuppetLint::Data.tokens = []
    end
  end
end

PuppetLint.new_check(:ghostbuster_hiera_files) do
  def hiera
    @hiera ||= if (hiera_file = ENV.fetch('HIERA_YAML_PATH', false))
                 YAML.load_file(hiera_file)
               else
                 hiera = ['hiera.yaml', '/etc/puppetlabs/puppet/hiera.yaml'].filter_map do |hf|
                   YAML.load_file(hf) if hf && File.exist?(hf)
                 end
                 hiera[0]
               end
  end

  def default_datadir
    hiera.dig('defaults', 'datadir') || 'data'
  end

  def hiera_datadir(hierarchy)
    (hierarchy['datadir'] || default_datadir).chomp('/')
  end

  def hiera_data_file?(path)
    # Only consider actual hiera data files (keep noise like .gitignore out).
    %w[.yaml .yml .eyaml].include?(File.extname(path))
  end

  def path_in_datadirs?(path)
    return false unless hiera

    @data_dirs ||= hiera['hierarchy'].map { |h| hiera_datadir(h) }.uniq
    # Match a data directory at the path start or after '/'.
    # Regexp.union combines directory alternatives and escapes special characters.
    # Example: ['data', 'private.d'] becomes %r{data|private\.d}.
    path.match?(%r{(^|/)#{Regexp.union(@data_dirs)}/})
  end

  def hiera_patterns
    patterns = []

    hiera['hierarchy'].each do |hierarchy|
      path_datadir = hiera_datadir(hierarchy)
      ([*hierarchy['path']] + [*hierarchy['paths']]).each do |level|
        next if level.nil? || level.empty?

        level = File.join(path_datadir, level)

        # Extract the names inside %{...} placeholders.
        # Example: 'data/%{trusted.certname}/%{facts.os}.yaml' becomes ['certname', ['fact', 'os']].
        fields = level.scan(/%\{([^}]+)\}/).flatten.map { |placeholder| puppetdb_field(placeholder) }

        # Replace escaped placeholders with captures for non-empty path values.
        # Example: 'data/%{trusted.certname}.yaml' becomes the regex source 'data/(.+)\.yaml'.
        escaped_level = Regexp.escape(level).gsub(/%\\\{[^}]+\\\}/, '(.+)')

        patterns << { regex: Regexp.new(escaped_level), fields: fields }
      end
    end

    patterns
  end

  def puppetdb_field(placeholder)
    # Remove a leading Puppet top-scope prefix.
    name = placeholder.sub(/^::/, '')

    case name
    when 'certname', 'clientcert', 'fqdn', 'trusted.certname'
      'certname'
    # Capture the complete fact name after 'facts.' or 'server_facts.'.
    # Example: 'facts.os' becomes ['fact', 'os']; 'server_facts.environment' becomes ['fact', 'environment'].
    when /\A(?:facts|server_facts)\.(.+)\z/
      ['fact', Regexp.last_match(1)]
    # Match names starting with 'trusted.'.
    when /\Atrusted\./
      # Other trusted fields cannot be queried reliably through PuppetDB.
      nil
    else
      ['fact', name]
    end
  end

  def coerce_fact_value(value)
    case value
    when 'true'
      true
    when 'false'
      false
    else
      value
    end
  end

  def check
    # Provides the path of the file being analysed as it was provided to puppet-lint to the check plugins.
    # path() is a method
    return unless path_in_datadirs?(path) && hiera_data_file?(path)

    puppetdb = PuppetGhostbuster::PuppetDB.new
    matched_supported = false
    matched_unsupported = false

    hiera_patterns.each do |pattern|
      match = path.match(pattern[:regex])
      next unless match

      if pattern[:fields].include?(nil)
        matched_unsupported = true
        next
      end

      matched_supported = true
      conditions = pattern[:fields].each_with_index.map do |field, index|
        value = match.captures[index]
        value = coerce_fact_value(value) unless field == 'certname'
        [:'=', field, value]
      end
      # Fixed paths such as common.yaml only require an active node.
      conditions << [:'=', 'deactivated', nil]
      query = conditions.reduce { |left, right| [:and, left, right] }
      return if puppetdb.client.request('nodes', query).data.any?
    end

    # Keep files whose only matches use unsupported trusted fields.
    return if matched_unsupported && !matched_supported

    notify :warning, {
      message: "Hiera File #{path} seems unused",
      line: 1,
      column: 1,
    }
  end
end
