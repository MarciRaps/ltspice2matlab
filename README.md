# LTspice2Matlab

Load .raw simulation files created with LTspice into MATLAB.

**LTspice2Matlab** imports an LTspice IV or LTspice XVII .raw waveform file
containing data from Transient Analysis (.tran), AC Analysis (.ac), DC Sweep
(.dc), Operating Point (.op), Transfer Function (.tf), FFT (.four), or Noise
(.noise) simulation, and converts voltages and currents vs. time (or frequency)
into a MATLAB data structure. It also supports import of stepped simulations.
This function can read compressed binary, uncompressed binary, and ASCII file
formats. In the case of compressed binary, the data is automatically
uncompressed using fast quadratic point insertion. This function handles very
large binary simulation files efficiently, and has an option to load only a
subset of a file's waveforms to reduce memory consumption. Type
`>> help LTspice2Matlab` for details.

Use **LTspice2Matlab** to import LTspice waveforms for additional analysis in
MATLAB, or for comparison with measured data. **LTspice2Matlab** has been
tested with LTspice IV and LTspice XVII, and the repository currently includes
examples generated with LTspice 26.1.1. It supports MATLAB R2016b and later.
Earlier MATLAB releases may work by replacing a few functions with equivalent,
less efficient alternatives.

## Getting started

The MATLAB functions are in the `Functions` folder. Add that folder to the
MATLAB path before calling them:

```matlab
addpath(fullfile(pwd, 'Functions'));
rawData = LTspice2Matlab('WPT_V1.raw');
```

Use `LTspice2Matlab('WPT_V1.raw', [], 1)` to read only the file header and
variable names. Pass a variable-index vector as the second argument to select
waveforms, and an integer as the third argument to downsample them.

The original version of this script created by Paul Wagner can be found on
[MATLAB Central][original].

## Updating LTspice parameters from MATLAB

`Matlab2LTspice` reads an LTspice `.net` file and updates parameters. Pass a
table with `Variable` and `Value` columns. Scalar values create or update a
`.param` directive; a vector creates or updates a `.step param ... list`
directive. Switching between scalar and vector values converts the directive
in either direction:

```matlab
parameters = table(["C_t1"; "C_t2"], ...
    ["[90p 100p 110p]"; "286p"], ...
    'VariableNames', {'Variable', 'Value'});
[netlist, netlistFile] = Matlab2LTspice("simulation.asc", parameters);
```

If a `.net` file is missing, the function asks before running the `.asc`
schematic in LTspice. If any requested parameter is not defined, MATLAB
displays a warning and leaves the netlist file unchanged.

## Running a simulation and importing stepped results

`runLTspiceSimulation` starts LTspice in batch mode and waits for it to exit
before importing the resulting `.raw` file. It combines waveform samples with
the `.step` records in the `.log` file:

```matlab
addpath('Functions');
[signals, simInfo] = runLTspiceSimulation(pwd, 'WPT_V1');
```

`signals` is a table with one row per sample, including the step number,
logged step parameter values, time (or the simulation's independent variable),
and waveform columns. MATLAB-safe column names are used for waveform names;
the original LTspice names are available in
`signals.Properties.VariableDescriptions`. `simInfo.stepInfo` contains one
row per logged step. Set `LTSPICE_EXECUTABLE` if LTspice is not installed in
one of the standard locations. Optional waveform selection and downsampling
arguments are passed through to `LTspice2Matlab`. The function also sets
MATLAB's numeric display to `long g` so table values are shown with at least
seven significant digits. The underlying waveform precision remains limited
by the precision stored in the LTspice `.raw` file.

[original]: https://www.mathworks.com/matlabcentral/fileexchange/23394-fast-import-of-compressed-binary-raw-files-created-with-ltspice-circuit-simulator
