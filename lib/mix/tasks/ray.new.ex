defmodule Mix.Tasks.Ray.New do
  use Mix.Task

  @shortdoc "Ray's multihomed OTP application template"

  @moduledoc """
  Creates a new multihomed OTP application with a Registry and
  DynamicSupervisor at the top, and a per-instance Supervisor ready to
  start below the DynamicSupervisor.

  mix ray.new NAME [--module ModuleName]

  You can use --module to override the one derived from the directory
  name if it would be wrong.
  """

  @impl Mix.Task
  def run(args) do
    {opts, [app_name | _], _} =
      OptionParser.parse(args, strict: [module: :string])

    mod_name = opts[:module] || Macro.camelize(app_name)

    File.mkdir_p!("#{app_name}/lib/#{app_name}")
    File.mkdir_p!("#{app_name}/lib/examples")
    File.mkdir_p!("#{app_name}/test")

    write_template(
      app_name,
      mod_name,
      "lib/#{app_name}.ex",
      application_template(mod_name)
    )

    write_template(
      app_name,
      mod_name,
      "lib/#{app_name}/supervisor.ex",
      supervisor_template(mod_name)
    )

    write_template(
      app_name,
      mod_name,
      "lib/examples/e_#{app_name}.ex",
      example_template(mod_name)
    )

    write_template(
      app_name,
      mod_name,
      "mix.exs",
      mix_template(app_name, mod_name)
    )

    write_template(
      app_name,
      mod_name,
      "test/#{app_name}_test.exs",
      test_template(mod_name)
    )

    write_template(
      app_name,
      mod_name,
      "test/test_helper.exs",
      "ExUnit.start()\n"
    )

    write_template(
      app_name,
      mod_name,
      ".formatter.exs",
      """
      # Used by "mix format"
      [
        inputs: ["{mix,.formatter}.exs", "{config,lib,test}/**/*.{ex,exs}"],
        line_length: 72
      ]
      """
    )

    write_template(
      app_name,
      mod_name,
      "README.md",
      readme_template(app_name)
    )

    write_template(
      app_name,
      mod_name,
      ".gitignore",
      gitignore_template(app_name)
    )

    Mix.shell().info([
      :green,
      "* created ",
      :reset,
      "#{app_name}/ — ready to go"
    ])
  end

  defp write_template(app_name, _mod_name, rel_path, content) do
    path = "#{app_name}/#{rel_path}"
    File.write!(path, content)
    Mix.shell().info([:green, "* creating ", :reset, path])
  end

  defp application_template(mod) do
    """
    defmodule #{mod} do
      @moduledoc \"""
      I am the top-level application module.

      I provide the Application.start/2 callback, starting the TopSupervisor
      with the global registry and the DynamicSupervisor over instances as
      children. The TopSupervisor is :one_for_all because a failure in either
      cannot be recovered from in isolation.

      I also provide the via/2 helper to expand an instance ID and module
      name into a :via tuple for addressing processes, and new/1 for
      instantiating a new instance.
      \"""

      use Application

      @doc \"""
      I am the Application.start/2 callback. I start the top supervisor and
      the global process registry.
      \"""
      @impl true
      def start(_type, _args) do
        children = [
          {DynamicSupervisor, name: __MODULE__.InstancesSupervisor},
          {Registry, keys: :unique, name: __MODULE__.Registry}
        ]

        Supervisor.start_link(
          children,
          strategy: :one_for_all,
          name: __MODULE__.TopSupervisor
        )
      end

      @doc \"""
      I start a new instance with the given instance ID string.
      \"""
      def new(instance_id) do
        DynamicSupervisor.start_child(
          __MODULE__.InstancesSupervisor,
          {__MODULE__.Supervisor, [instance_id: instance_id]}
        )
      end

      @doc \"""
      I return the :via tuple for an instance ID and module name.
      \"""
      def via(id, module) do
        {:via, Registry, {__MODULE__.Registry, {id, module}}}
      end
    end
    """
  end

  defp supervisor_template(mod) do
    """
    defmodule #{mod}.Supervisor do
      @moduledoc \"""
      I am the top-level supervisor of an individual instance.
      \"""

      import #{mod}
      use Supervisor

      @doc \"""
      I start and link the top-level instance supervisor. I must be passed
      the keyword parameter :instance_id to name the instance.
      \"""
      def start_link(opts) do
        id = opts[:instance_id]
        Supervisor.start_link(__MODULE__, opts, name: via(id, __MODULE__))
      end

      @doc \"""
      I am the Supervisor.init/1 callback. I must be passed the keyword
      parameter :instance_id to name the instance.
      \"""
      @impl true
      def init(opts) do
        id = opts[:instance_id]
        Process.set_label({id, __MODULE__})
        children = []
        Supervisor.init(children, strategy: :one_for_one)
      end
    end
    """
  end

  defp example_template(mod) do
    """
    defmodule Examples.E#{mod} do
      @moduledoc \"""
      I hold the examples for #{mod}.
      \"""

      use ExExample

      defp rand_instance_id() do
        :crypto.strong_rand_bytes(8)
        |> Base.encode16(case: :lower)
      end

      example new_instance(id \\\\ rand_instance_id()) do
        {:ok, _pid} = #{mod}.new(id)
      end
    end
    """
  end

  defp mix_template(app, mod) do
    """
    defmodule #{mod}.MixProject do
      use Mix.Project

      def project do
        [
          app: :#{app},
          version: "0.1.0",
          elixir: "~> 1.19",
          start_permanent: Mix.env() == :prod,
          deps: deps(),

          # Docs
          name: "#{app}",
          docs: &docs/0
        ]
      end

      def application do
        [
          mod: {#{mod}, []},
          extra_applications: [:logger, :observer, :wx]
        ]
      end

      defp deps do
        [
          {:ex_example, "~> 0.1.1"},
          {:typed_struct, "~> 0.3.0"},
          # non-runtime dependencies below
          {:credo, "~> 1.7.17", only: [:dev, :test], runtime: false},
          {:dialyxir, "~> 1.4.7", only: [:dev, :test], runtime: false},
          {:ex_doc, "~> 0.40", only: :dev, runtime: false}
        ]
      end

      defp docs do
        [
          main: "readme",
          extras: ["README.md"]
        ]
      end
    end
    """
  end

  defp test_template(mod) do
    """
    defmodule #{mod}Test do
      use ExExample.ExUnit, for: Examples.E#{mod}
    end
    """
  end

  defp gitignore_template(app) do
    """
    # The directory Mix will write compiled artifacts to.
    /_build/

    # If you run "mix test --cover", coverage assets end up here.
    /cover/

    # The directory Mix downloads your dependencies sources to.
    /deps/

    # Where third-party dependencies like ExDoc output generated docs.
    /doc/

    # Temporary files, for example, from tests.
    /tmp/

    # If the VM crashes, it generates a dump, let's ignore it too.
    erl_crash.dump

    # Also ignore archive artifacts (built via "mix archive.build").
    *.ez

    # Ignore package tarball (built via "mix hex.build").
    #{app}-*.tar
    """
  end

  defp readme_template(app) do
    """
    # #{app}

    I am #{app}, which has not yet been described.
    """
  end
end
