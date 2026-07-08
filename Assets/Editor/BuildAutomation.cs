using System;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEditor.Build.Reporting;
using UnityEngine;

namespace ConcursoAI.Editor
{
    public static class BuildAutomation
    {
        private const string DefaultBuildName = "ConcursoAI";

        [MenuItem("Build/Build Windows Player")]
        public static void BuildWindows()
        {
            string outputPath = GetArgumentValue("-buildOutputPath", "Builds/Windows");
            string buildName = GetArgumentValue("-buildName", DefaultBuildName);

            BuildOptions buildOptions = BuildOptions.None;
            if (HasArgument("-development"))
                buildOptions |= BuildOptions.Development;

            string[] scenes = EditorBuildSettings.scenes
                .Where(scene => scene.enabled)
                .Select(scene => scene.path)
                .ToArray();

            if (scenes.Length == 0)
                Fail("No enabled scenes found in EditorBuildSettings.");

            Directory.CreateDirectory(outputPath);

            string exePath = Path.Combine(outputPath, buildName + ".exe");
            BuildPlayerOptions options = new BuildPlayerOptions
            {
                scenes = scenes,
                locationPathName = exePath,
                target = BuildTarget.StandaloneWindows64,
                options = buildOptions
            };

            BuildReport report = BuildPipeline.BuildPlayer(options);
            BuildSummary summary = report.summary;

            if (summary.result != BuildResult.Succeeded)
            {
                Fail($"Build failed with result {summary.result}. Errors: {summary.totalErrors}");
                return;
            }

            Debug.Log($"Build succeeded: {summary.outputPath} ({summary.totalSize} bytes)");
            if (Application.isBatchMode)
                EditorApplication.Exit(0);
        }

        private static string GetArgumentValue(string name, string fallback)
        {
            string[] args = Environment.GetCommandLineArgs();
            for (int i = 0; i < args.Length - 1; i++)
            {
                if (args[i].Equals(name, StringComparison.OrdinalIgnoreCase))
                    return args[i + 1];
            }

            return fallback;
        }

        private static bool HasArgument(string name)
        {
            return Environment.GetCommandLineArgs()
                .Any(arg => arg.Equals(name, StringComparison.OrdinalIgnoreCase));
        }

        private static void Fail(string message)
        {
            Debug.LogError(message);
            if (Application.isBatchMode)
                EditorApplication.Exit(1);
            else
                throw new InvalidOperationException(message);
        }
    }
}
