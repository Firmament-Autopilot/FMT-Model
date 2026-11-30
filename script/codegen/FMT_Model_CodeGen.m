function FMT_Model_CodeGen
%FMT_MODEL_CODEGEN Build selected FMT Simulink models and deploy their code.
% Uses classic MATLAB UI and Java APIs compatible with R2018b and newer releases.

scriptDirectory = fileparts(mfilename('fullpath'));
root = fileparts(fileparts(scriptDirectory));
buildRoot = fullfile(root,'build');
settingsDirectory = fullfile(buildRoot,'fmt_model_codegen');
settings = loadSettings(settingsDirectory,root);
downloadProcess=[];
downloadReader=[];
downloadTimer=[];
downloadStopping=false;
if ~strcmpi(pwd, root)
    % Keep model-relative initialization scripts and project paths predictable.
    addpath(root);
end

modelNames={'Plant','INS','FMS','Controller'};
models=struct('name',{},'category',{},'path',{},'target',{},'check',{});
for k=1:numel(modelNames)
    modelPath=which([modelNames{k} '.slx']);
    if isempty(modelPath), modelPath=which(modelNames{k}); end
    map=inferVariant(modelPath,modelNames{k});
    item.name=modelNames{k};
    item.category=map{1};
    item.path=modelPath;
    item.target=map;
    item.check=[];
    models(end+1)=item; %#ok<AGROW>
end

fig = figure('Name','FMT Model Code Generation','NumberTitle','off', ...
    'MenuBar','none','ToolBar','none','Resize','on','Units','normalized', ...
    'Position',[0.14 0.10 0.72 0.80],'Visible','off', ...
    'CloseRequestFcn',@closeWindow);
set(fig,'Units','pixels','Color',get(0,'DefaultUicontrolBackgroundColor'));
titleText = makeLabel('FMT-Model Code Generation Tool');
set(titleText,'FontWeight','bold');

vehicle = readWorkspaceValue('VEHICLE');
airframe = readWorkspaceValue('AIRFRAME');

vehicleLabel = makeLabel('VEHICLE');
vehicleText = makeLabel(vehicle);
airframeLabel = makeLabel('AIRFRAME');
airframeText = makeLabel(airframe);

modelsHeading = makeLabel('Select Models');
set(modelsHeading,'FontWeight','bold');
pathLabels = gobjects(size(models));
for k=1:numel(models)
    models(k).check=uicontrol(fig,'Style','checkbox','String',models(k).name, ...
        'Value',~isempty(models(k).path),'Enable',onOff(~isempty(models(k).path)));
    pathLabels(k) = makeLabel('');
    set(pathLabels(k),'TooltipString',models(k).path);
end

deploymentHeading = makeLabel('Code Generation and Deployment');
set(deploymentHeading,'FontWeight','bold');
copyCheck = uicontrol(fig,'Style','checkbox','String','Copy generated code to FMT-Firmware', ...
    'Value',settings.copyEnabled,'Callback',@updateDeploymentControls);
firmwarerootLabel = makeLabel('FMT-Firmware root');
firmwareEdit = uicontrol(fig,'Style','edit','String',settings.firmware, ...
    'HorizontalAlignment','left','Enable','off');
browseButton = uicontrol(fig,'Style','pushbutton','String','Browse...', ...
    'Enable','off','Callback',@browseFirmware);
targetLabel = makeLabel('BSP Target folder');
targetEdit = uicontrol(fig,'Style','edit','String',settings.target, ...
    'HorizontalAlignment','left','Enable','off');
targetHelp = makeLabel('Relative to firmware root; must contain SConstruct');
compileCheck = uicontrol(fig,'Style','checkbox','String','Build FMT-Firmware', ...
    'Value',settings.compileEnabled,'Callback',@updateDeploymentControls);
simLabel = makeLabel('SIM Mode');
simModes={'None','SIH','HIL','Plant','VR'};
simIndex=find(strcmp(simModes,settings.simMode),1);
if isempty(simIndex), simIndex=1; end
simPopup = uicontrol(fig,'Style','popupmenu','String',simModes,'Value',simIndex, ...
    'Enable','off');
jobsLabel = makeLabel('Parallel jobs');
jobsEdit = uicontrol(fig,'Style','edit','String',settings.jobs,'HorizontalAlignment','left', ...
    'Enable','off');
outputHeading = makeLabel('Build output');
set(outputHeading,'FontWeight','bold');
logBox = uicontrol(fig,'Style','listbox','String',{'Ready. Verify the resolved models before building.'}, ...
    'Max',2,'Min',0);
runButton = uicontrol(fig,'Style','pushbutton','String','Run', ...
    'FontWeight','bold','Callback',@runTask);
downloadButton = uicontrol(fig,'Style','pushbutton','String','Download', ...
    'Callback',@downloadAction);
cancelButton = uicontrol(fig,'Style','pushbutton','String','Cancel','Callback',@closeWindow);
textMeasure = makeLabel('');
set(textMeasure,'Visible','off');
set(findall(fig,'Type','uicontrol'),'Units','pixels','FontUnits','points','FontSize',10);
set(titleText,'FontSize',13);
updateDeploymentControls();
resizeUI(fig,[]);
set(fig,'SizeChangedFcn',@resizeUI);
set(fig,'Visible','on');

    function handle = makeLabel(value)
        handle = uicontrol(fig,'Style','text','String',value,'HorizontalAlignment','left');
    end

    function resizeUI(~,~)
        margin = 12;
        gap = 4;
        sectionGap = 10;
        textPadding = 8;
        verticalPadding = 4;
        checkboxWidth = 26;
        simWidth = 86;
        jobsWidth = 72;

        set(textMeasure,'String','Ag');
        singleLineExtent = get(textMeasure,'Extent');
        labelHeight = ceil(singleLineExtent(4)) + verticalPadding;
        modelCheckHeight = max(20,labelHeight-2*verticalPadding);
        set(textMeasure,'String',sprintf('Ag\nAg'));
        twoLineExtent = get(textMeasure,'Extent');
        pathHeight = max(labelHeight,ceil(twoLineExtent(4)) + verticalPadding);
        titleExtent = get(titleText,'Extent');
        titleHeight = ceil(titleExtent(4)) + verticalPadding;
        controlHeight = max(26,labelHeight+2);
        popupHeight = min(controlHeight,max(20,ceil(singleLineExtent(4))));
        popupOffset = floor((controlHeight-popupHeight)/2);
        % Static text starts at the top of its control, while inputs center their text.
        lineHeight = twoLineExtent(4) - singleLineExtent(4);
        fieldLabelHeight = ceil(singleLineExtent(4)) + 1;
        fieldLabelOffset = max(1-gap,floor((controlHeight+lineHeight)/2)-fieldLabelHeight);

        infoWidth = max(labelWidth(vehicleLabel),labelWidth(airframeLabel)) + textPadding;
        modelCheckWidth = checkboxWidth + max(arrayfun(@labelWidth,[models.check])) + textPadding;
        modelPathOffset = modelCheckWidth + gap;
        fieldLabelWidth = max(labelWidth(firmwarerootLabel),labelWidth(targetLabel)) + textPadding;
        browseWidth = max(80,labelWidth(browseButton)+2*textPadding);
        simLabelWidth = labelWidth(simLabel) + textPadding;
        jobsLabelWidth = labelWidth(jobsLabel) + textPadding;
        buttonWidths = [80 max(100,measuredWidth('Download')+3*textPadding) 80];
        footerWidth = sum(buttonWidths) + 2*gap;

        minLeftWidth = max([labelWidth(titleText)+textPadding, ...
            infoWidth+gap+measuredWidth('Not available')+textPadding, ...
            modelPathOffset+240, labelWidth(deploymentHeading)+textPadding, ...
            labelWidth(copyCheck)+checkboxWidth+textPadding, ...
            labelWidth(compileCheck)+checkboxWidth+textPadding, ...
            fieldLabelWidth+130+browseWidth+2*gap, labelWidth(targetHelp)+textPadding, ...
            simLabelWidth+simWidth+jobsLabelWidth+jobsWidth+4*gap, footerWidth]);
        minRightWidth = max(270,labelWidth(outputHeading)+textPadding);

        headerHeights = [titleHeight labelHeight labelHeight labelHeight];
        modelHeights = repmat(pathHeight,1,numel(models));
        deploymentHeights = [labelHeight controlHeight controlHeight controlHeight ...
            labelHeight controlHeight controlHeight];
        rowHeights = [headerHeights modelHeights deploymentHeights];
        rowGaps = gap*ones(size(rowHeights));
        rowGaps(3) = sectionGap;
        rowGaps(numel(headerHeights)+numel(models)) = sectionGap;
        rowGaps(end) = sectionGap;
        minWidth = 2*margin + minLeftWidth + sectionGap + minRightWidth;
        minHeight = 2*margin + sum(rowHeights+rowGaps) + controlHeight;

        window = get(fig,'Position');
        windowSize = max(window(3:4),[minWidth minHeight]);
        if any(window(3:4) < windowSize)
            window(2) = window(2) + window(4) - windowSize(2);
            window(3:4) = windowSize;
            set(fig,'Position',window);
        end

        left = margin;
        leftWidth = minLeftWidth + floor((windowSize(1)-minWidth)/2);
        right = left + leftWidth + sectionGap;
        rightWidth = windowSize(1) - right - margin;
        rowBottoms = windowSize(2) - margin - cumsum(rowHeights+[0 rowGaps(1:end-1)]);
        headerY = rowBottoms(1:numel(headerHeights));
        modelY = rowBottoms(numel(headerHeights)+(1:numel(models)));
        deploymentY = rowBottoms(end-numel(deploymentHeights)+1:end);

        set(titleText,'Position',[left headerY(1) leftWidth titleHeight]);
        valueX = left + infoWidth + gap;
        valueWidth = leftWidth - infoWidth - gap;
        set(vehicleLabel,'Position',[left headerY(2) infoWidth labelHeight]);
        set(vehicleText,'Position',[valueX headerY(2) valueWidth labelHeight]);
        set(airframeLabel,'Position',[left headerY(3) infoWidth labelHeight]);
        set(airframeText,'Position',[valueX headerY(3) valueWidth labelHeight]);
        set(modelsHeading,'Position',[left headerY(4) leftWidth labelHeight]);

        pathX = left + modelPathOffset;
        pathWidth = leftWidth - modelPathOffset;
        for modelIndex = 1:numel(models)
            checkY = modelY(modelIndex) + pathHeight - modelCheckHeight;
            set(models(modelIndex).check,'Position',[left checkY modelCheckWidth modelCheckHeight]);
            pathLabel = pathLabels(modelIndex);
            previousPosition = get(pathLabel,'Position');
            set(pathLabel,'Position',[pathX modelY(modelIndex) pathWidth pathHeight]);
            if previousPosition(3) ~= pathWidth
                set(pathLabel,'String',formatModelPath(models(modelIndex).path,pathWidth-textPadding));
            end
        end

        set(deploymentHeading,'Position',[left deploymentY(1) leftWidth labelHeight]);
        set(copyCheck,'Position',[left deploymentY(2) leftWidth controlHeight]);
        fieldX = left + fieldLabelWidth + gap;
        fieldWidth = leftWidth - fieldLabelWidth - gap;
        set(firmwarerootLabel,'Position', ...
            [left deploymentY(3)+fieldLabelOffset fieldLabelWidth fieldLabelHeight]);
        set(firmwareEdit,'Position',[fieldX deploymentY(3) fieldWidth-browseWidth-gap controlHeight]);
        set(browseButton,'Position',[left+leftWidth-browseWidth deploymentY(3) browseWidth controlHeight]);
        set(targetLabel,'Position', ...
            [left deploymentY(4)+fieldLabelOffset fieldLabelWidth fieldLabelHeight]);
        set(targetEdit,'Position',[fieldX deploymentY(4) fieldWidth controlHeight]);
        set(targetHelp,'Position',[left deploymentY(5) leftWidth labelHeight]);
        set(compileCheck,'Position',[left deploymentY(6) leftWidth controlHeight]);

        simX = left + simLabelWidth + gap;
        jobsLabelX = simX + simWidth + 2*gap;
        jobsX = jobsLabelX + jobsLabelWidth + gap;
        set(simLabel,'Position',[left deploymentY(7)+fieldLabelOffset simLabelWidth fieldLabelHeight]);
        set(simPopup,'Position',[simX deploymentY(7)+popupOffset simWidth popupHeight]);
        set(jobsLabel,'Position',[jobsLabelX deploymentY(7)+fieldLabelOffset jobsLabelWidth fieldLabelHeight]);
        set(jobsEdit,'Position',[jobsX deploymentY(7) jobsWidth controlHeight]);

        logTop = headerY(1) - gap;
        set(outputHeading,'Position',[right headerY(1)+titleHeight-labelHeight rightWidth labelHeight]);
        set(logBox,'Position',[right margin rightWidth logTop-margin]);
        buttons = [runButton downloadButton cancelButton];
        buttonX = left + floor((leftWidth-footerWidth)/2);
        for buttonIndex = 1:numel(buttons)
            set(buttons(buttonIndex),'Position',[buttonX margin buttonWidths(buttonIndex) controlHeight]);
            buttonX = buttonX + buttonWidths(buttonIndex) + gap;
        end
    end

    function width = labelWidth(control)
        extent = get(control,'Extent');
        width = ceil(extent(3));
    end

    function width = measuredWidth(value)
        set(textMeasure,'String',value);
        width = labelWidth(textMeasure);
    end

    function shown = formatModelPath(path,maxWidth)
        if isempty(path)
            shown = 'Not found on MATLAB path';
            return;
        end
        shown = path;
        if measuredWidth(path) <= maxWidth
            return;
        end

        firstLine = fitPathLine(path,maxWidth,false);
        secondLine = path(numel(firstLine)+1:end);
        needsEllipsis = measuredWidth(secondLine) > maxWidth;
        % Break at a directory boundary if it fits or the middle is omitted.
        separator = find(firstLine=='\' | firstLine=='/',1,'last');
        if ~isempty(separator) && (needsEllipsis || measuredWidth(path(separator+1:end)) <= maxWidth)
            firstLine = path(1:separator);
            secondLine = path(separator+1:end);
        end
        if needsEllipsis
            secondLine = fitPathLine(secondLine,maxWidth,true);
            separator = find(secondLine=='\' | secondLine=='/',1,'first');
            if ~isempty(separator)
                secondLine = ['...' secondLine(separator:end)];
            end
        end
        shown = sprintf('%s\n%s',firstLine,secondLine);
    end

    function line = fitPathLine(path,maxWidth,keepEnd)
        low = 0;
        high = numel(path);
        line = '';
        while low <= high
            count = floor((low+high)/2);
            if keepEnd
                candidate = ['...' path(end-count+1:end)];
            else
                candidate = path(1:count);
            end
            if measuredWidth(candidate) <= maxWidth
                line = candidate;
                low = count+1;
            else
                high = count-1;
            end
        end
    end

    function updateDeploymentControls(varargin)
        buildEnabled=get(compileCheck,'Value')~=0;
        buildControlEnabled=onOff(buildEnabled);
        set(browseButton,'Enable','on');
        set(firmwarerootLabel,'Enable','on'); set(firmwareEdit,'Enable','on');
        set(targetLabel,'Enable','on'); set(targetEdit,'Enable','on');
        set(targetHelp,'Enable','on'); set(airframeLabel,'Enable',buildControlEnabled);
        set(airframeText,'Enable',buildControlEnabled);
        set(simLabel,'Enable',buildControlEnabled); set(simPopup,'Enable',buildControlEnabled);
        set(jobsLabel,'Enable',buildControlEnabled); set(jobsEdit,'Enable',buildControlEnabled);
        refreshAirframe([],[]);
    end

    function downloadAction(~,~)
        if ~isempty(downloadProcess)
            if downloadProcess.isAlive()
                requestDownloadStop();
                return;
            end
            finishDownload(double(downloadProcess.exitValue()));
        end
        fwRoot=strtrim(get(firmwareEdit,'String'));
        target=strtrim(get(targetEdit,'String'));
        try
            targetPath=resolveTargetPath(fwRoot,target);
        catch err
            errordlg(err.message,'FMT Model Download'); return;
        end
        if ~exist(fullfile(targetPath,'uploader.py'),'file')
            errordlg(['uploader.py was not found in ' targetPath],'FMT Model Download'); return;
        end
        commandParts={'python','uploader.py'};
        command=javaArray('java.lang.String',numel(commandParts));
        for commandIndex=1:numel(commandParts)
            command(commandIndex)=java.lang.String(commandParts{commandIndex});
        end
        builder=java.lang.ProcessBuilder(command);
        builder.directory(java.io.File(targetPath));
        builder.redirectErrorStream(true);
        try
            downloadProcess=builder.start();
            downloadReader=java.io.BufferedReader( ...
                java.io.InputStreamReader(downloadProcess.getInputStream()));
        catch err
            % If the process started but its output reader could not be
            % created, do not leave an unmonitored uploader running.
            if ~isempty(downloadProcess)
                try
                    if downloadProcess.isAlive(), downloadProcess.destroyForcibly(); end
                catch
                    try, downloadProcess.destroy(); catch, end
                end
            end
            downloadProcess=[];
            downloadReader=[];
            errordlg(['Could not start python uploader.py: ' err.message], ...
                'FMT Model Download');
            return;
        end
        downloadStopping=false;
        set(downloadButton,'String','Stop','Enable','on');
        appendLog(['Starting python uploader.py in ' targetPath]); drawnow;
        downloadTimer=timer('ExecutionMode','fixedSpacing','Period',0.2, ...
            'BusyMode','drop','TimerFcn',@pollDownload);
        start(downloadTimer);
    end

    function pollDownload(~,~)
        if isempty(downloadProcess), finishDownload(-1); return; end
        try
            while downloadReader.ready()
                outputLine=downloadReader.readLine();
                if isempty(outputLine), break; end
                appendLog(char(outputLine));
            end
            if ~downloadProcess.isAlive()
                finishDownload(double(downloadProcess.exitValue()));
            end
        catch err
            appendLog(['Download monitor error: ' err.message]);
            requestDownloadStop();
        end
    end

    function requestDownloadStop()
        if isempty(downloadProcess), return; end
        downloadStopping=true;
        set(downloadButton,'String','Download','Enable','off');
        appendLog('Stop requested for uploader.py.'); drawnow;
        try
            downloadProcess.destroyForcibly();
        catch
            downloadProcess.destroy();
        end
    end

    function finishDownload(exitCode)
        % Capture any output buffered after the process exits.
        if ~isempty(downloadReader)
            try
                while downloadReader.ready()
                    outputLine=downloadReader.readLine();
                    if isempty(outputLine), break; end
                    appendLog(char(outputLine));
                end
            catch
            end
        end
        if downloadStopping
            appendLog('uploader.py stopped.');
        elseif exitCode==0
            appendLog('uploader.py completed successfully.');
        else
            appendLog(sprintf('uploader.py exited with code %d.',exitCode));
        end
        if ~isempty(downloadReader)
            try, downloadReader.close(); catch, end
        end
        downloadReader=[];
        downloadProcess=[];
        downloadStopping=false;
        if ~isempty(downloadTimer) && isvalid(downloadTimer)
            stop(downloadTimer); delete(downloadTimer);
        end
        downloadTimer=[];
        if ishghandle(downloadButton), set(downloadButton,'String','Download','Enable','on'); end
    end

    function refreshAirframe(~,~)
        value=readWorkspaceValue('AIRFRAME');
        set(airframeText,'String',value);
    end
    function browseFirmware(~,~)
        selected=uigetdir(get(firmwareEdit,'String'),'Select FMT-Firmware root');
        if ~isequal(selected,0), set(firmwareEdit,'String',selected); end
    end
    function runTask(~,~)
        vehicle=readWorkspaceValue('VEHICLE');
        airframe=readWorkspaceValue('AIRFRAME');
        set(vehicleText,'String',vehicle);
        set(airframeText,'String',airframe);
        selected=[];
        for modelIndex=1:numel(models)
            if get(models(modelIndex).check,'Value'), selected(end+1)=modelIndex; end %#ok<AGROW>
        end
        doCopy=get(copyCheck,'Value')~=0;
        doCompile=get(compileCheck,'Value')~=0;
        if isempty(selected) && ~doCopy && ~doCompile
            errordlg('Select at least one model or choose Copy or Build FMT-Firmware.', ...
                'FMT Model'); return;
        end
        if isempty(selected) && doCopy
            copySelection=find(arrayfun(@(model)~isempty(model.path),models));
            if isempty(copySelection)
                errordlg('No models are available on the MATLAB path to copy generated code for.', ...
                    'FMT Model'); return;
            end
        else
            copySelection=selected;
        end
        for q=selected(:)'
            if isempty(models(q).path) || ~exist(models(q).path,'file')
                errordlg(['Selected model is not on the current MATLAB path: ' models(q).name],'FMT Model'); return;
            end
        end
        fwRoot=strtrim(get(firmwareEdit,'String'));
        if doCompile && ~doCopy
            answer=questdlg(['Generated model code will not be copied to FMT-Firmware. ' ...
                'Continue with the firmware build using the code already in the firmware tree?'], ...
                'Build FMT-Firmware','Continue','Cancel','Cancel');
            if ~strcmp(answer,'Continue'), return; end
        end
        if (doCopy || doCompile) && ~exist(fwRoot,'dir')
            errordlg('Invalid FMT-Firmware root directory.','FMT Model'); return;
        end
        if doCopy && ~exist(fullfile(fwRoot,'src','model'),'dir')
            errordlg('Invalid FMT-Firmware path: src/model not found.','FMT Model'); return;
        end
        if doCopy
            for q=copySelection(:)'
                map=models(q).target;
                mappedDir=fullfile(fwRoot,'src','model',map{1},map{2},'lib');
                if ~exist(mappedDir,'dir')
                    errordlg(['No matching model directory in the firmware checkout: ' mappedDir], ...
                        'FMT Model'); return;
                end
            end
        end
        if doCompile
            target=strtrim(get(targetEdit,'String'));
            simOptions=get(simPopup,'String');
            simMode=simOptions{get(simPopup,'Value')};
            jobs=strtrim(get(jobsEdit,'String'));
            if isempty(regexp(target,'^[A-Za-z0-9_./\\-]+$','once')) || ...
                    isempty(regexp(simMode,'^[A-Za-z0-9_-]+$','once')) || ...
                    isempty(regexp(jobs,'^[1-9][0-9]*$','once')) || strcmp(airframe,'Not available')
                errordlg('Target, SIM_Mode, job count, or AIRFRAME is invalid.','FMT Model'); return;
            end
            if isempty(regexp(vehicle,'^[A-Za-z][A-Za-z0-9_-]*$','once'))
                errordlg('Could not read a valid VEHICLE variable from the MATLAB workspace.','FMT Model'); return;
            end
            targetPath=fullfile(fwRoot,strrep(target,'/',filesep));
            firmwareCanonical=char(java.io.File(fwRoot).getCanonicalPath());
            targetCanonical=char(java.io.File(targetPath).getCanonicalPath());
            if ispc
                targetIsInsideFirmware=strncmpi(targetCanonical, ...
                    [firmwareCanonical filesep],length(firmwareCanonical)+1);
            else
                targetIsInsideFirmware=strncmp(targetCanonical, ...
                    [firmwareCanonical filesep],length(firmwareCanonical)+1);
            end
            if ~targetIsInsideFirmware
                errordlg('Target must be a relative path inside the FMT-Firmware root.','FMT Model'); return;
            end
            if ~exist(fullfile(targetPath,'SConstruct'),'file')
                errordlg('SConstruct was not found in the selected target directory.','FMT Model'); return;
            end
        end
        set(runButton,'Enable','off'); drawnow;
        cleanup=onCleanup(@()set(runButton,'Enable','on')); %#ok<NASGU>
        try
            if ~exist(buildRoot,'dir'), mkdir(buildRoot); end
            set_param(0,'CodeGenFolder',buildRoot); set_param(0,'CacheFolder',buildRoot);
            for q=selected(:)'
                appendLog(['Building ' models(q).name ': ' models(q).path]); drawnow;
                [~,mdl]=fileparts(models(q).path);
                if ~bdIsLoaded(mdl), load_system(models(q).path); end
                slbuild(mdl);
                appendLog([models(q).name ' code generation complete.']); drawnow;
                if doCopy
                    source=findCodeDirectory(buildRoot,mdl);
                    if isempty(source), error('Generated code directory not found for %s.',mdl); end
                    map=models(q).target;
                    destination=fullfile(fwRoot,'src','model',map{1},map{2},'lib');
                    copyGeneratedCode(source,destination);
                    appendLog(['Copied to ' destination]); drawnow;
                end
            end
            if doCopy && isempty(selected)
                for q=copySelection(:)'
                    [~,mdl]=fileparts(models(q).path);
                    source=findCodeDirectory(buildRoot,mdl);
                    if isempty(source)
                        error('Generated code directory not found for %s. Build the model first.',mdl);
                    end
                    map=models(q).target;
                    destination=fullfile(fwRoot,'src','model',map{1},map{2},'lib');
                    copyGeneratedCode(source,destination);
                    appendLog(['Copied existing generated code to ' destination]); drawnow;
                end
            end
            if doCompile
                args={['-j' jobs],['--vehicle=' vehicle],['--airframe=' airframe],['--sim=' simMode]};
                appendLog(['Running scons ' strjoin(args,' ') ' in ' targetPath]); drawnow;
                runScons(targetPath,args,@appendLog);
                appendLog('SCons build succeeded.');
            end
            appendLog('All selected tasks completed.');
            msgbox('Selected tasks completed successfully.','FMT Model');
        catch err
            appendLog(['Failed: ' err.message]);
            errordlg(err.message,'FMT Model execution failed');
        end
    end
    function appendLog(message)
        old=get(logBox,'String'); if ischar(old), old={old}; end
        old{end+1}=message; set(logBox,'String',old,'Value',numel(old)); drawnow;
    end
    function closeWindow(~,~)
        if ~isempty(downloadTimer) && isvalid(downloadTimer)
            stop(downloadTimer); delete(downloadTimer);
        end
        downloadTimer=[];
        if ~isempty(downloadProcess)
            try
                if downloadProcess.isAlive(), downloadProcess.destroyForcibly(); end
            catch
                try, downloadProcess.destroy(); catch, end
            end
        end
        if ~isempty(downloadReader)
            try, downloadReader.close(); catch, end
        end
        downloadProcess=[];
        downloadReader=[];
        simOptions=get(simPopup,'String');
        selectedSimMode=simOptions{get(simPopup,'Value')};
        saveSettings(settingsDirectory,get(firmwareEdit,'String'),get(targetEdit,'String'), ...
            selectedSimMode,get(jobsEdit,'String'),get(copyCheck,'Value'), ...
            get(compileCheck,'Value'));
        if ishghandle(fig), delete(fig); end
    end
end

function targetPath=resolveTargetPath(firmwareRoot,target)
if isempty(firmwareRoot) || ~exist(firmwareRoot,'dir')
    error('Invalid FMT-Firmware root directory.');
end
if isempty(regexp(target,'^[A-Za-z0-9_./\\-]+$','once'))
    error('Target folder contains unsupported characters.');
end
targetPath=fullfile(firmwareRoot,strrep(target,'/',filesep));
firmwareCanonical=char(java.io.File(firmwareRoot).getCanonicalPath());
targetCanonical=char(java.io.File(targetPath).getCanonicalPath());
if ispc
    targetIsInsideFirmware=strncmpi(targetCanonical,[firmwareCanonical filesep], ...
        length(firmwareCanonical)+1);
else
    targetIsInsideFirmware=strncmp(targetCanonical,[firmwareCanonical filesep], ...
        length(firmwareCanonical)+1);
end
if ~targetIsInsideFirmware
    error('Target must be a relative path inside the FMT-Firmware root.');
end
if ~exist(fullfile(targetPath,'SConstruct'),'file')
    error('SConstruct was not found in the selected target directory.');
end
end

function value=readWorkspaceValue(variableName)
value='Not available';
existsInBase=evalin('base',['exist(''' variableName ''',''var'')']);
if ~existsInBase, return; end
rawValue=evalin('base',variableName);
if ischar(rawValue)
    value=strtrim(rawValue);
elseif isnumeric(rawValue) && isscalar(rawValue)
    value=num2str(rawValue);
elseif isstring(rawValue) && isscalar(rawValue)
    value=char(rawValue);
end
if isempty(value), value='Not available'; end
end

function variant=inferVariant(modelPath,kind)
category=lower(kind);
if strcmpi(kind,'Controller'), category='control'; end
variant={category,['template_' lower(kind)]};
if isempty(modelPath), return; end
modelDirectory=fileparts(modelPath);
[categoryDirectory,variantName]=fileparts(modelDirectory);
[~,categoryName]=fileparts(categoryDirectory);
if strcmpi(categoryName,'Controller')
    category='control';
else
    category=lower(categoryName);
end
variantName=lower(regexprep(variantName,'[^A-Za-z0-9]+','_'));

% Firmware Plant paths use vehicle names for these two model folders.
if strcmpi(categoryName,'Plant')
    if strcmpi(variantName,'mc_plant'), variantName='multicopter'; end
    if strcmpi(variantName,'fw_plant'), variantName='fixwing'; end
end
variant={category,variantName};
end

function settings=loadSettings(settingsDirectory,root)
settings=struct('firmware','','target','target/cuav/v5_nano','simMode','None', ...
    'jobs','16','copyEnabled',0,'compileEnabled',0);
path=fullfile(settingsDirectory,'FMT_Model_CodeGen_Config.mat');
if exist(path,'file')
    try
        saved=load(path,'settings');
        if isfield(saved,'settings')
            fields=fieldnames(settings);
            for k=1:numel(fields)
                if isfield(saved.settings,fields{k}), settings.(fields{k})=saved.settings.(fields{k}); end
            end
        end
    catch
    end
end
if isempty(settings.firmware)
    candidate=fullfile(fileparts(root),'FMT-Firmware');
    if exist(fullfile(candidate,'src','model'),'dir'), settings.firmware=candidate; end
end
end

function saveSettings(settingsDirectory,firmware,target,simMode,jobs,copyEnabled,compileEnabled)
settings=struct('firmware',firmware,'target',target,'simMode',simMode,'jobs',jobs, ...
    'copyEnabled',copyEnabled,'compileEnabled',compileEnabled);
try
    if ~exist(settingsDirectory,'dir'), mkdir(settingsDirectory); end
    save(fullfile(settingsDirectory,'FMT_Model_CodeGen_Config.mat'),'settings');
catch
    warning('FMT:CodeGen:SettingsSave','Unable to save code generation settings.');
end
end

function value=onOff(condition)
if condition, value='on'; else, value='off'; end
end

function codeDir=findCodeDirectory(buildRoot,modelName)
codeDir=''; candidates=dir(fullfile(buildRoot,[modelName '*_rtw']));
for k=1:numel(candidates)
    if candidates(k).isdir && ~isempty(regexp(candidates(k).name,'_(ert|grt|autosar)_rtw$','once'))
        codeDir=fullfile(buildRoot,candidates(k).name); return;
    end
end
end

function copyGeneratedCode(source,destination)
files=[dir(fullfile(source,'*.c'));dir(fullfile(source,'*.h')); ...
    dir(fullfile(source,'*.cpp'));dir(fullfile(source,'*.hpp'))];
if isempty(files), error('No generated C/C++ source or header files in %s',source); end
if ~exist(destination,'dir'), mkdir(destination); end
clearDirectoryContents(destination);
for k=1:numel(files)
    copyfile(fullfile(source,files(k).name),fullfile(destination,files(k).name),'f');
end
end

function clearDirectoryContents(folder)
entries=dir(folder);
for k=1:numel(entries)
    name=entries(k).name;
    if strcmp(name,'.') || strcmp(name,'..'), continue; end
    entryPath=fullfile(folder,name);
    if entries(k).isdir
        [removed,message]=rmdir(entryPath,'s');
        if ~removed, error('Unable to remove directory %s: %s',entryPath,message); end
    else
        delete(entryPath);
        if exist(entryPath,'file'), error('Unable to remove file %s.',entryPath); end
    end
end
end

function runScons(workingDirectory,args,logFunction)
% Use cmd.exe for Windows batch launchers; use SCons directly on Unix systems.
if ispc
    commandParts={'cmd.exe','/d','/c',['scons ' strjoin(args,' ')]};
else
    commandParts=[{'scons'},args];
end
command=javaArray('java.lang.String',numel(commandParts));
for k=1:numel(commandParts), command(k)=java.lang.String(commandParts{k}); end
builder=java.lang.ProcessBuilder(command);
builder.directory(java.io.File(workingDirectory)); builder.redirectErrorStream(true);
try
    process=builder.start();
catch err
    error('Could not launch scons. Ensure SCons is installed and on PATH. %s',err.message);
end
reader=java.io.BufferedReader(java.io.InputStreamReader(process.getInputStream()));
while true
    line=reader.readLine();
    if isempty(line), break; end
    logFunction(char(line));
end
status=process.waitFor();
if status~=0, error('SCons exited with code %d.',status); end
end
