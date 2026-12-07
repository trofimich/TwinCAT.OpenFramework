using System.Buffers.Binary;
using System.Text;
using System.Xml;
using System.Xml.Linq;
using TwinCAT;
using TwinCAT.Ads;
using TwinCAT.Ads.TypeSystem;
using TwinCAT.TypeSystem;

const string controllerPath = "MAIN.TestAutomationUnit";
const int port = 864;
const int junitChunkSize = 1023;
const int mainDiagnosticSize = 500;
const int contractDiagnosticSize = 255;

if (!TryParseArguments(args, out Guid runId, out bool startRun, out int timeoutSeconds, out string? junitPath))
{
    Console.Error.WriteLine(
        "Usage: OpenFramework.TestCli --run-id <uuid> [--start] [timeout-seconds: 1..86400] [--junit <path>]");
    return 2;
}

byte[] runIdBytes = runId.ToByteArray(bigEndian: true);
ulong runIdHigh = BinaryPrimitives.ReadUInt64BigEndian(runIdBytes);
ulong runIdLow = BinaryPrimitives.ReadUInt64BigEndian(runIdBytes.AsSpan(sizeof(ulong)));

using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(timeoutSeconds));
using var client = new AdsClient();
string operation = $"read the test results on local ADS port {port}";
try
{
    if (junitPath is not null)
    {
        operation = $"prepare the JUnit output at '{junitPath}'";
        junitPath = Path.GetFullPath(junitPath);
        Directory.CreateDirectory(Path.GetDirectoryName(junitPath)!);
        File.Delete(junitPath);
    }

    operation = $"read the test results on local ADS port {port}";
    client.Connect(port);
    var loader = SymbolLoaderFactory.Create(client, SymbolLoaderSettings.DefaultDynamic);
    var symbols = await loader.GetSymbolsAsync(deadline.Token);
    if (!symbols.Succeeded)
        throw new InvalidOperationException($"Could not load PLC symbols (ADS: {symbols.ErrorCode}).");

    if (symbols.Symbols is not { } symbolCollection ||
        !symbolCollection.TryGetInstance(controllerPath, out var controller) ||
        controller is null)
    {
        throw new InvalidOperationException($"Could not resolve {controllerPath}.");
    }

    if (startRun)
    {
        operation = $"start test run {runId}";
        await RequestRun(controller);
        Console.WriteLine($"PLC accepted run {runId}.");
    }

    operation = $"read test run {runId}";
    var (mainExit, contractFailures, junitLength, mainDiagnostic, contractDiagnostic) = await ReadRunSummary(controller);
    Console.WriteLine($"Run {runId}. Main tree exit code: {mainExit}. Failed runner contract scenarios: {contractFailures}.");

    if (mainExit != 0 && !string.IsNullOrWhiteSpace(mainDiagnostic))
        Console.Error.WriteLine(mainDiagnostic);
    if (contractFailures > 0 && !string.IsNullOrWhiteSpace(contractDiagnostic))
        Console.Error.WriteLine(contractDiagnostic);

    if (mainExit < 0)
    {
        Console.Error.WriteLine("Main test run aborted.");
        return 2;
    }

    if (junitPath is not null)
    {
        operation = $"export the JUnit report to '{junitPath}'";
        XDocument report = await ReadJUnitReport(controller, junitLength, mainExit, contractFailures, contractDiagnostic);
        await PublishJUnitReport(report, junitPath, deadline.Token);
        Console.WriteLine($"JUnit report written to '{junitPath}'.");
    }

    if (mainExit > 0 || contractFailures > 0)
        return 1;

    Console.WriteLine("Both suites passed.");
    return 0;
}
catch (Exception) when (deadline.IsCancellationRequested)
{
    Console.Error.WriteLine($"Timed out after {timeoutSeconds} seconds while trying to {operation}.");
    return 2;
}
catch (Exception ex)
{
    Console.Error.WriteLine($"Could not {operation}: {ex.Message}");
    return 2;
}

static bool TryParseArguments(string[] arguments, out Guid id, out bool start, out int timeout, out string? outputPath)
{
    id = Guid.Empty;
    start = false;
    timeout = 180;
    outputPath = null;
    bool timeoutSpecified = false;

    for (int index = 0; index < arguments.Length; index++)
    {
        string argument = arguments[index];
        if (argument == "--junit")
        {
            if (outputPath is not null || ++index == arguments.Length ||
                string.IsNullOrWhiteSpace(arguments[index]) || arguments[index].StartsWith("--", StringComparison.Ordinal))
                return false;

            outputPath = arguments[index];
        }
        else if (argument == "--run-id")
        {
            if (id != Guid.Empty || ++index == arguments.Length ||
                !Guid.TryParseExact(arguments[index], "D", out id) || id == Guid.Empty)
                return false;
        }
        else if (argument == "--start")
        {
            if (start)
                return false;

            start = true;
        }
        else
        {
            if (timeoutSpecified || !int.TryParse(argument, out timeout) || timeout is < 1 or > 86400)
                return false;

            timeoutSpecified = true;
        }
    }

    return id != Guid.Empty;
}

async Task RequestRun(ISymbol controller)
{
    while (true)
    {
        var (status, outputs) = await CallRunRpc(controller, "RequestFullTestRun", [runIdHigh, runIdLow]);
        if (status is RunRpcStatus.NotReady or RunRpcStatus.Retry)
        {
            await Task.Delay(250, deadline.Token);
            continue;
        }

        if (status != RunRpcStatus.Accepted)
            throw new InvalidOperationException($"PLC refused run {runId} ({status}).");

        if (outputs is not [ulong acceptedHigh, ulong acceptedLow] ||
            acceptedHigh != runIdHigh || acceptedLow != runIdLow)
            throw new InvalidDataException("The acknowledgement did not contain the requested run ID.");

        return;
    }
}

async Task<(int MainExit, int ContractFailures, uint JunitLength, string MainDiagnostic, string ContractDiagnostic)>
    ReadRunSummary(ISymbol controller)
{
    AnyTypeSpecifier[] summaryTypes =
    [
        new(typeof(int)),
        new(typeof(int)),
        new(typeof(uint)),
        new(typeof(string), mainDiagnosticSize, Encoding.Unicode),
        new(typeof(string), contractDiagnosticSize, Encoding.ASCII)
    ];

    while (true)
    {
        var (status, outputs) = await CallRunRpc(controller, "ReadFullTestRun", [runIdHigh, runIdLow], summaryTypes);
        if (status is RunRpcStatus.Pending or RunRpcStatus.Retry)
        {
            await Task.Delay(250, deadline.Token);
            continue;
        }

        if (status != RunRpcStatus.Ready)
            throw new InvalidOperationException($"Run {runId} is unavailable ({status}).");

        if (outputs is not [int mainExit, int contractFailures, uint junitLength, string mainDiagnostic, string contractDiagnostic]
            || contractFailures < 0)
            throw new InvalidDataException("The PLC returned an invalid test run summary.");

        return (mainExit, contractFailures, junitLength, mainDiagnostic, contractDiagnostic);
    }
}

async Task<(RunRpcStatus Status, object[]? Outputs)> CallRunRpc(
    ISymbol controller, string method, object[] inputs, AnyTypeSpecifier[]? outputTypes = null)
{
    var result = await client.InvokeRpcMethodAsync(
        controller.InstancePath, method, inputs, outputTypes, null, deadline.Token);

    if (!result.Succeeded || result.ReturnValue is not byte status || status > (byte)RunRpcStatus.Retry)
        throw new InvalidOperationException($"RPC {method} failed or returned an invalid status (ADS: {result.ErrorCode}).");

    return ((RunRpcStatus)status, result.OutValues);
}

async Task<XDocument> ReadJUnitReport(
    ISymbol controller, uint contentLength, int mainExit, int contractFailures, string contractDiagnostic)
{
    if (contentLength == 0)
        throw new InvalidOperationException("The PLC JUnit report is unavailable.");

    var content = new StringBuilder();
    AnyTypeSpecifier[] chunkTypes = [new(typeof(string), junitChunkSize, Encoding.ASCII)];
    for (uint offset = 0; offset < contentLength;)
    {
        uint expectedLength = Math.Min((uint)junitChunkSize, contentLength - offset);
        var (status, outputs) = await CallRunRpc(
            controller, "ReadRunJUnitChunk", [runIdHigh, runIdLow, offset], chunkTypes);

        if (status == RunRpcStatus.Retry)
        {
            await Task.Delay(250, deadline.Token);
            continue;
        }

        if (status != RunRpcStatus.Ready)
            throw new InvalidOperationException($"Run {runId} became unavailable at JUnit byte {offset} ({status}).");

        if (outputs is not [string chunk] || chunk.Length != expectedLength)
            throw new InvalidDataException($"The PLC returned an invalid JUnit chunk at byte {offset}.");

        content.Append(chunk);
        offset += expectedLength;
    }

    using var reader = XmlReader.Create(new StringReader(content.ToString()));
    XDocument document = XDocument.Load(reader);
    if (document.Root is not { } root || root.Name != "testsuites")
        throw new InvalidDataException("Expected a JUnit testsuites root.");

    XElement[] suites = root.Elements().ToArray();
    if (suites.Length != 1 || suites[0].Name != "testsuite")
        throw new InvalidDataException("Expected one main JUnit testsuite from the PLC.");

    XElement mainSuite = suites[0];
    XElement[] mainCases = mainSuite.Elements("testcase").ToArray();
    int mainFailures = mainCases.Count(testCase => testCase.Element("failure") is not null);
    int mainSkipped = mainCases.Count(testCase => testCase.Element("skipped") is not null);
    if (mainFailures != mainExit)
        throw new InvalidDataException("The JUnit failure count differs from the main test result.");

    mainSuite.SetAttributeValue("tests", mainCases.Length);
    mainSuite.SetAttributeValue("failures", mainFailures);
    mainSuite.SetAttributeValue("skipped", mainSkipped);

    var contractCase = new XElement("testcase",
        new XAttribute("name", "TestRunnerContractTest"),
        new XAttribute("classname", "OpenFramework.RunnerContracts"));
    int failedContractCases = contractFailures > 0 ? 1 : 0;
    if (failedContractCases > 0)
    {
        contractCase.Add(new XElement("failure",
            new XAttribute("type", "RunnerContractFailure"),
            new XAttribute("message", $"Failed runner contract scenarios: {contractFailures}."),
            contractDiagnostic));
    }

    root.Add(new XElement("testsuite",
        new XAttribute("name", "OpenFramework.RunnerContracts"),
        new XAttribute("tests", 1),
        new XAttribute("failures", failedContractCases),
        contractCase));
    root.SetAttributeValue("tests", mainCases.Length + 1);
    root.SetAttributeValue("failures", mainFailures + failedContractCases);
    root.SetAttributeValue("skipped", mainSkipped);
    return document;
}

static async Task PublishJUnitReport(XDocument report, string outputPath, CancellationToken cancellationToken)
{
    // Keep the staging file on the same filesystem so the final rename publishes a complete file.
    string temporaryPath = Path.Combine(Path.GetDirectoryName(outputPath)!, $".{Guid.NewGuid():N}.tmp");
    var stream = new FileStream(temporaryPath, FileMode.CreateNew, FileAccess.Write, FileShare.None);
    try
    {
        await using (stream)
            await report.SaveAsync(stream, SaveOptions.DisableFormatting, cancellationToken);

        cancellationToken.ThrowIfCancellationRequested();
        File.Move(temporaryPath, outputPath);
    }
    catch
    {
        File.Delete(temporaryPath);
        throw;
    }
}

enum RunRpcStatus : byte
{
    Unavailable = 0,
    Accepted = 1,
    Pending = 2,
    Ready = 3,
    Busy = 4,
    NotReady = 5,
    InvalidRequest = 6,
    Retry = 7
}
