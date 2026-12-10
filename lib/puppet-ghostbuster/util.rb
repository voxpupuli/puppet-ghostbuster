class PuppetGhostbuster
  class Util
    class << self
      def environment_root
        File.expand_path(PuppetLint.configuration.ghostbuster_environment_root || '.')
      end

      def absolute_path(path, base = environment_root)
        File.expand_path(path, base)
      end

      def manifests
        reference_files('**/manifests/**/*.pp')
      end

      def templates
        reference_files('**/templates/**/*')
      end

      def reference_files(pattern)
        root = environment_root
        Dir.glob(pattern, base: root).map { |file| File.join(root, file) }.select { |file| File.file?(file) }
      end

      def search_file(name, search)
        return search_file_regexp(name, search) if search.is_a?(Regexp)

        File.foreach(name) do |line|
          return true if line.include?(search)
        end
      end

      def search_file_regexp(name, search)
        File.foreach(name) do |line|
          return true if line.match?(search)
        end
      end
    end
  end
end
