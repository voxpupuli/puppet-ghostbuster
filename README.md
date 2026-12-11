puppet-ghostbuster
==================

[![License](https://img.shields.io/github/license/voxpupuli/puppet-ghostbuster.svg)](https://github.com/voxpupuli/puppet-ghostbuster/blob/master/LICENSE)
[![Test](https://github.com/voxpupuli/puppet-ghostbuster/actions/workflows/test.yml/badge.svg)](https://github.com/voxpupuli/puppet-ghostbuster/actions/workflows/test.yml)
[![Release](https://github.com/voxpupuli/puppet-ghostbuster/actions/workflows/release.yml/badge.svg)](https://github.com/voxpupuli/puppet-ghostbuster/actions/workflows/release.yml)
[![RubyGem Version](https://img.shields.io/gem/v/puppet-ghostbuster.svg)](https://rubygems.org/gems/puppet-ghostbuster)
[![RubyGem Downloads](https://img.shields.io/gem/dt/puppet-ghostbuster.svg)](https://rubygems.org/gems/puppet-ghostbuster)
[![Donated by Camptocamp](https://img.shields.io/badge/donated%20by-camptocamp-fb7047.svg)](#transfer-notice)

When you have dead puppet code hanging around ...
*Who you gonna call ?*


This gems helps puppet users to find dead code by displaying unused classes, defined resources, template and files.

This gems only support PuppetDB APi v4 (PuppetDB 3+)

Supports OpenVox 8 and 9 with Ruby 3.2 or newer.

Usage
-----

Select a check with `--check NAME` and a directory with `--data-dir DIR`.
For example, to check Hiera data files recursively:

```shell
bundle exec ghostbuster --check hiera_files \
  --hiera-file /path/to/environment/hiera.yaml \
  --data-dir /path/to/environment/data
```

The command selects `.yaml`, `.yml` and `.eyaml` files and runs only `ghostbuster_hiera_files`.
`--hiera-file` overrides `HIERA_YAML_PATH`; without either, the usual Hiera configuration search applies.
`--data-dir` selects the files to scan; it does not override the `datadir` settings in the Hiera configuration.
Relative Hiera `datadir` settings are resolved against the directory containing `hiera.yaml`.
The selected files must match those settings, and dynamic `datadir` placeholders must already be resolved.
Paths passed on the command line are relative to the current working directory or absolute.
Exit status is `0` for no findings and `1` for findings or an error, including a directory without files matching the selected check.
Use `ghostbuster --help` to display the available options.

Use `--exclude PATTERN` to exclude paths matching a Ruby regular expression, relative to `--data-dir`.
For example, `--exclude 'archive|scratch'` excludes paths containing either name, including their directory contents.
Use `--exclude '(^|/)(archive|scratch)/'` to match only those directory names rather than substrings.
Use `--exclude '^nodes/test-.*\.yaml$'` to exclude matching YAML files under `nodes/`.
Quote patterns to prevent shell interpretation; pass the expression without enclosing `/` delimiters.
Exclusions apply to check targets; checks may still read excluded files when searching for references.
If no files remain after exclusion, the command returns exit status `1`.

For other checks, pass the Puppet environment root as `--data-dir`:

```shell
bundle exec ghostbuster --check classes --data-dir /path/to/environment
bundle exec ghostbuster --check templates --data-dir /path/to/environment
```

Manifest and template reference searches use the selected environment root, independently of the caller's working directory.
All checks normalize input paths to absolute paths against this root; `.` and `..` components are resolved.
The CLI keeps the working directory unchanged and restores the previous reference root after each run.
When using the checks directly through Ruby, set `PuppetLint.configuration.ghostbuster_environment_root` to an absolute path.
Relative input paths are interpreted against this root; absolute input paths are also accepted.
Without an explicit root, direct puppet-lint usage continues to search from the current working directory.
They do not require a Hiera configuration.

| Check | Selected files below `--data-dir` |
| --- | --- |
| `classes`, `defines` | `**/manifests/**/*.pp` |
| `facts` | `**/lib/facter/**/*.rb` |
| `files` | `**/files/**/*` |
| `functions` | `**/lib/puppet/parser/functions/*.rb` |
| `hiera_files` | `**/*.{yaml,yml,eyaml}` |
| `templates` | `**/templates/**/*.{erb,epp}` |
| `types` | `**/lib/puppet/type/*.rb` |

To run the existing puppet-lint plugins directly:

```shell
$ find . -type f -exec puppet-lint --only-checks ghostbuster_classes,ghostbuster_defines,ghostbuster_facts,ghostbuster_files,ghostbuster_functions,ghostbuster_hiera_files,ghostbuster_templates,ghostbuster_types {} \+
```

**the command has to be executed in your environment root, e.g. /etc/puppetlabs/code/environments/production/**

Environment variables
---------------------

### HIERA_YAML_PATH

The location of the `hiera.yaml` file. Defaults to `./hiera.yaml` or `/etc/puppetlabs/puppet/hiera.yaml` whichever is found first.

### PUPPETDB_URL

The URL of PuppetDB.
If unset, uses the first server URL from `puppetdb.conf` when the PuppetDB integration is available,
otherwise `https://<server>:8081` using the `server` setting in `puppet.conf`.
OpenVox 9 has no default `server`, so configure it or set `PUPPETDB_URL` explicitly.

### PUPPETDB_CACERT_FILE

Your site’s CA certificate

### PUPPETDB_CERT_FILE

An SSL certificate signed by your site’s Puppet CA

### PUPPETDB_KEY_FILE

The private key for that certificate

### PE_TOKEN

If set, PE token authentication will be used instead of certificate authentication.
Value may be a token _or_ path to a file containing a token.

Plugins
-------

### ghostbuster_classes

Find unused classes in PuppetDB.

### ghostbuster_defines

Find unused defined types in PuppetDB.

### ghostbuster_facts

Find unused facts in Puppet manifests and templates.

### ghostbuster_files

Find unused files in PuppetDB or in Puppet manifests.

### ghostbuster_functions

Find unused functions in Puppet manifests or templates.

### ghostbuster_hiera_files

Find unused hiera files in PuppetDB.

Each hierarchy entry uses its own `datadir`, falling back to `defaults.datadir` or `data` if neither is configured.
Relative data directories are resolved against the directory containing the selected `hiera.yaml`.
Only files inside those resolved directories are checked; matching a directory name elsewhere in a path is insufficient.
For example, `/srv/environment/hiera.yaml` with `datadir: data` checks `/srv/environment/data/nodes/example.yaml`
and ignores `/srv/other/data/nodes/example.yaml`.

### ghostbuster_templates

Find unused templates in Puppet manifests.

### ghostbuster_types

Find unused types in Puppet manifests.

Example output
--------------

TODO
```
$ find . -type f -exec puppet-lint --only-checks ghostbuster_classes,ghostbuster_defines,ghostbuster_files,ghostbuster_hiera_files,ghostbuster_templates {} \+
./modules/foo/manifests/install.pp - WARNING: Class Foo::Install seems unused on line 1
./modules/foo/manifests/service.pp - WARNING: Class Foo::Service seems unused on line 1
./modules/foo/manifests/init.pp - WARNING: Class Foo seems unused on line 1
./modules/bar/manifests/baz.pp - WARNING: Define Bar::Baz seems unused on line 1
./modules/modulename/templates/foo.erb - WARNING: Template modulename/foo.erb seems unused on line 1
./modules/modulename/templates/bar.erb - WARNING: Template modulename/bar.erb seems unused on line 1
./modules/modulename/templates/baz.erb - WARNING: Template modulename/baz.erb seems unused on line 1
./modules/foo/files/bar.txt - WARNING: File foo/bar.txt seems unused on line 1
./modules/foo/files/baz.txt - WARNING: File foo/baz.txt seems unused on line 1
```

## Transfer Notice

This plugin was originally authored by [Camptocamp](http://www.camptocamp.com).
The maintainer preferred that Puppet Community take ownership of the module for future improvement and maintenance.
Existing pull requests and issues were transferred over, please fork and continue to contribute here instead of Camptocamp.

Previously: https://github.com/camptocamp/puppet-ghostbuster
