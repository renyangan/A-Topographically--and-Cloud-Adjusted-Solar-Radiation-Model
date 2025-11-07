function SolarRadiationCalculator_Complete()
% SOLARRADIATIONCALCULATOR_COMPLETE 太阳辐射计算器 - 参数传递修复版
%
% 特点：
% - 完全修复界面布局问题
% - 自适应屏幕尺寸
% - 确保所有组件正确显示
% - 修复参数传递问题，确保用户设置的参数正确传递到计算函数

% 获取屏幕尺寸
screenSize = get(0, 'ScreenSize');
screenWidth = screenSize(3);
screenHeight = screenSize(4);

% 计算窗口尺寸和位置（确保完全显示）
windowWidth = min(1000, screenWidth - 100);
windowHeight = min(750, screenHeight - 150);

% 窗口居中显示
windowX = (screenWidth - windowWidth) / 2;
windowY = (screenHeight - windowHeight) / 2;

% 确保窗口不会超出屏幕边界
windowX = max(50, windowX);
windowY = max(50, windowY);

% 创建主窗口
hFig = uifigure('Name', '太阳辐射计算器 v3.0', ...
               'Position', [windowX, windowY, windowWidth, windowHeight], ...
               'Resize', 'on', ...
               'CloseRequestFcn', @closeApp);

% 全局数据结构
appData = struct();
appData.paths = struct('dem', '', 'sunpos', '', 'cloud', '', 'output', '');
appData.params = struct('direct', 194.1, 'diffuse', 79.9, 'albedo', 0.3, 'interval', 0.5, 'debug', false);
appData.sunTrack = struct('latitude', 36.03, 'longitude', 103.73, 'year', 2024);
appData.isCalculating = false;
appData.statusMessages = {};

% 设置全局数据
guidata(hFig, appData);

% 创建界面元素
createGUI(hFig);

% 显示启动消息
addStatus(hFig, '太阳辐射计算器已启动');
addStatus(hFig, '版本：v3.0 - 参数传递修复版');
addStatus(hFig, '新增功能：太阳运动轨迹计算、地形阴影时长计算');
addStatus(hFig, '请设置参数开始计算');

fprintf('✅ 太阳辐射计算器GUI已启动！\n');

%% ===============================
%  GUI创建函数
%% ===============================
function createGUI(hFig)
    % 获取窗口尺寸
    figPos = hFig.Position;
    figWidth = figPos(3);
    figHeight = figPos(4);
    
    % 计算面板尺寸（留出边距）
    margin = 10;
    leftPanelWidth = round(figWidth * 0.48);
    rightPanelWidth = figWidth - leftPanelWidth - 3 * margin;
    panelHeight = figHeight - 2 * margin;
    
    %% 左侧面板 - 计算设置
    leftPanel = uipanel(hFig, 'Title', '计算设置', ...
                       'Position', [margin, margin, leftPanelWidth, panelHeight], ...
                       'FontWeight', 'bold', 'FontSize', 10);
    
    % 太阳运动轨迹计算区域高度
    sunTrackHeight = 160;
    
    %% 1. 太阳运动轨迹计算区域
    sunTrackPanel = uipanel(leftPanel, 'Title', '太阳运动轨迹计算', ...
                           'Position', [5, panelHeight - sunTrackHeight - 25, leftPanelWidth - 10, sunTrackHeight], ...
                           'FontWeight', 'bold', 'FontSize', 10);
    
    % 太阳轨迹面板内组件
    y_start = sunTrackHeight - 50;
    
    % 第一行：纬度和经度
    uilabel(sunTrackPanel, 'Text', '纬度 (°):', 'Position', [10, y_start, 60, 20], 'FontWeight', 'bold');
    hLatSpin = uispinner(sunTrackPanel, 'Position', [75, y_start, 80, 22], ...
                        'Limits', [-90, 90], 'Value', 36.03, 'Step', 0.01, ...
                        'ValueDisplayFormat', '%.2f', ...
                        'ValueChangedFcn', @(src,~) updateSunTrackParam(hFig, 'latitude', src.Value));
    
    uilabel(sunTrackPanel, 'Text', '经度 (°):', 'Position', [170, y_start, 60, 20], 'FontWeight', 'bold');
    hLonSpin = uispinner(sunTrackPanel, 'Position', [235, y_start, 80, 22], ...
                        'Limits', [-180, 180], 'Value', 103.73, 'Step', 0.01, ...
                        'ValueDisplayFormat', '%.2f', ...
                        'ValueChangedFcn', @(src,~) updateSunTrackParam(hFig, 'longitude', src.Value));
    
    % 第二行：年份
    y_start = y_start - 30;
    uilabel(sunTrackPanel, 'Text', '年份:', 'Position', [10, y_start, 40, 20], 'FontWeight', 'bold');
    hYearSpin = uispinner(sunTrackPanel, 'Position', [75, y_start, 80, 22], ...
                         'Limits', [1900, 2100], 'Value', 2024, 'Step', 1, ...
                         'ValueDisplayFormat', '%.0f', ...
                         'ValueChangedFcn', @(src,~) updateSunTrackParam(hFig, 'year', src.Value));
    
    % 位置提示
    y_start = y_start - 25;
    uilabel(sunTrackPanel, 'Text', '默认位置：兰州市 (36.03°N, 103.73°E)', ...
           'Position', [10, y_start, 300, 18], 'FontSize', 9, 'FontColor', [0.6, 0.6, 0.6]);
    
    % 按钮区域
    y_start = y_start - 35;
    hSunTrackBtn = uibutton(sunTrackPanel, 'Text', '计算太阳轨迹', ...
                           'Position', [10, y_start, 120, 30], ...
                           'BackgroundColor', [0.8, 0.2, 0.4], ...
                           'FontWeight', 'bold', 'FontSize', 11, ...
                           'ButtonPushedFcn', @(~,~) calculateSunTrack(hFig));
    
    hExportSunBtn = uibutton(sunTrackPanel, 'Text', '导出太阳位置', ...
                            'Position', [140, y_start, 120, 30], ...
                            'BackgroundColor', [0.4, 0.6, 0.8], ...
                            'FontWeight', 'bold', 'FontSize', 11, ...
                            'Enable', 'off', ...
                            'ButtonPushedFcn', @(~,~) exportSunPosition(hFig));
    
    %% 2. 地表辐射量计算区域
    radiationPanelY = 5;
    radiationPanelHeight = panelHeight - sunTrackHeight - 50;
    
    radiationPanel = uipanel(leftPanel, 'Title', '地表辐射量计算', ...
                            'Position', [5, radiationPanelY, leftPanelWidth - 10, radiationPanelHeight], ...
                            'FontWeight', 'bold', 'FontSize', 10);
    
    % 辐射面板内组件
    y_pos = radiationPanelHeight - 40;
    row_height = 25;
    
    % 文件输入区域标题
    uilabel(radiationPanel, 'Text', '输入文件设置', 'Position', [10, y_pos, 100, 20], ...
           'FontWeight', 'bold', 'FontSize', 10);
    
    % DEM文件
    y_pos = y_pos - row_height;
    uilabel(radiationPanel, 'Text', 'DEM文件:', 'Position', [10, y_pos, 70, 20], 'FontWeight', 'bold');
    hDEMEdit = uieditfield(radiationPanel, 'text', 'Position', [85, y_pos, leftPanelWidth - 160, 22], ...
                          'Placeholder', '选择DEM高程数据文件');
    uibutton(radiationPanel, 'Text', '浏览', 'Position', [leftPanelWidth - 70, y_pos, 55, 22], ...
            'FontSize', 10, 'ButtonPushedFcn', @(~,~) browseDEM(hFig, hDEMEdit));
    
    % 太阳位置文件
    y_pos = y_pos - row_height;
    uilabel(radiationPanel, 'Text', '太阳位置:', 'Position', [10, y_pos, 70, 20], 'FontWeight', 'bold');
    hSunEdit = uieditfield(radiationPanel, 'text', 'Position', [85, y_pos, leftPanelWidth - 160, 22], ...
                          'Placeholder', '选择太阳位置数据文件');
    uibutton(radiationPanel, 'Text', '浏览', 'Position', [leftPanelWidth - 70, y_pos, 55, 22], ...
            'FontSize', 10, 'ButtonPushedFcn', @(~,~) browseSunPos(hFig, hSunEdit));
    
    % 云量数据文件
    y_pos = y_pos - row_height;
    uilabel(radiationPanel, 'Text', '云量数据:', 'Position', [10, y_pos, 70, 20], 'FontWeight', 'bold');
    hCloudEdit = uieditfield(radiationPanel, 'text', 'Position', [85, y_pos, leftPanelWidth - 160, 22], ...
                            'Placeholder', '选择云量数据文件');
    uibutton(radiationPanel, 'Text', '浏览', 'Position', [leftPanelWidth - 70, y_pos, 55, 22], ...
            'FontSize', 10, 'ButtonPushedFcn', @(~,~) browseCloud(hFig, hCloudEdit));
    
    % 输出目录
    y_pos = y_pos - row_height;
    uilabel(radiationPanel, 'Text', '输出目录:', 'Position', [10, y_pos, 70, 20], 'FontWeight', 'bold');
    hOutputEdit = uieditfield(radiationPanel, 'text', 'Position', [85, y_pos, leftPanelWidth - 160, 22], ...
                             'Placeholder', '选择计算结果输出目录');
    uibutton(radiationPanel, 'Text', '浏览', 'Position', [leftPanelWidth - 70, y_pos, 55, 22], ...
            'FontSize', 10, 'ButtonPushedFcn', @(~,~) browseOutput(hFig, hOutputEdit));
    
    % 计算参数设置标题
    y_pos = y_pos - 35;
    uilabel(radiationPanel, 'Text', '计算参数设置', 'Position', [10, y_pos, 100, 20], ...
           'FontWeight', 'bold', 'FontSize', 10);
    
    % 调试模式
    y_pos = y_pos - row_height;
    hDebugCheck = uicheckbox(radiationPanel, 'Text', '调试模式 (生成详细可视化)', ...
                            'Position', [10, y_pos, 200, 20], ...
                            'ValueChangedFcn', @(src,~) updateDebugMode(hFig, src.Value));
    
    % 第一行参数：直射辐射和散射辐射 - 修正初始值
    y_pos = y_pos - row_height;
    uilabel(radiationPanel, 'Text', '直射辐射:', 'Position', [10, y_pos, 70, 20]);
    hDirectSpin = uispinner(radiationPanel, 'Position', [85, y_pos, 80, 22], ...
                           'Limits', [0, 1000], 'Value', 684.1, ...  
                           'ValueDisplayFormat', '%.1f', ...
                           'ValueChangedFcn', @(src,~) updateParam(hFig, 'direct', src.Value));
    
    uilabel(radiationPanel, 'Text', '散射辐射:', 'Position', [180, y_pos, 70, 20]);
    hDiffuseSpin = uispinner(radiationPanel, 'Position', [255, y_pos, 80, 22], ...
                            'Limits', [0, 500], 'Value', 249.9, ...
                            'ValueDisplayFormat', '%.1f', ...
                            'ValueChangedFcn', @(src,~) updateParam(hFig, 'diffuse', src.Value));
    
    % 第二行参数：地表反照率和时间间隔（时间间隔固定为0.5）
    y_pos = y_pos - row_height;
    uilabel(radiationPanel, 'Text', '地表反照率:', 'Position', [10, y_pos, 70, 20]);
    hAlbedoSpin = uispinner(radiationPanel, 'Position', [85, y_pos, 80, 22], ...
                           'Limits', [0, 1], 'Step', 0.01, 'Value', 0.3, ...  
                           'ValueDisplayFormat', '%.2f', ...
                           'ValueChangedFcn', @(src,~) updateParam(hFig, 'albedo', src.Value));
    
    % 时间间隔标签和固定值显示
    uilabel(radiationPanel, 'Text', '时间间隔:', 'Position', [180, y_pos, 70, 20]);
    uilabel(radiationPanel, 'Text', '0.5 小时 (固定)', ...
           'Position', [255, y_pos, 80, 22], ...
           'FontWeight', 'bold', 'FontColor', [0.3, 0.3, 0.3]);
    
    % 计算操作标题
    y_pos = y_pos - 35;
    uilabel(radiationPanel, 'Text', '计算操作', 'Position', [10, y_pos, 80, 20], ...
           'FontWeight', 'bold', 'FontSize', 10);
    
    % 第一排按钮
    y_pos = y_pos - 40;
    hCalcBtn = uibutton(radiationPanel, 'Text', '开始辐射计算', ...
                       'Position', [10, y_pos, 110, 32], ...
                       'BackgroundColor', [0.2, 0.8, 0.2], ...
                       'FontWeight', 'bold', 'FontSize', 10, ...
                       'Enable', 'off', ...
                       'ButtonPushedFcn', @(~,~) startCalculation(hFig));
    
    hViewBtn = uibutton(radiationPanel, 'Text', '查看辐射结果', ...
                       'Position', [130, y_pos, 110, 32], ...
                       'BackgroundColor', [0.2, 0.4, 0.8], ...
                       'FontWeight', 'bold', 'FontSize', 10, ...
                       'Enable', 'off', ...
                       'ButtonPushedFcn', @(~,~) viewResults(hFig));
    
    hResetBtn = uibutton(radiationPanel, 'Text', '重置界面', ...
                        'Position', [250, y_pos, 80, 32], ...
                        'BackgroundColor', [0.7, 0.7, 0.7], ...
                        'FontWeight', 'bold', 'FontSize', 10, ...
                        'ButtonPushedFcn', @(~,~) resetGUI(hFig));
    
    % 第二排按钮
    y_pos = y_pos - 40;
    hShadowBtn = uibutton(radiationPanel, 'Text', '计算阴影时长', ...
                         'Position', [10, y_pos, 110, 32], ...
                         'BackgroundColor', [0.8, 0.4, 0.2], ...
                         'FontWeight', 'bold', 'FontSize', 10, ...
                         'Enable', 'off', ...
                         'ButtonPushedFcn', @(~,~) startShadowCalculation(hFig));
    
    hViewShadowBtn = uibutton(radiationPanel, 'Text', '查看阴影结果', ...
                             'Position', [130, y_pos, 110, 32], ...
                             'BackgroundColor', [0.6, 0.3, 0.7], ...
                             'FontWeight', 'bold', 'FontSize', 10, ...
                             'Enable', 'off', ...
                             'ButtonPushedFcn', @(~,~) viewShadowResults(hFig));
    
    % 功能说明
    y_pos = y_pos - 30;
    if y_pos > 10  % 确保有足够空间显示说明文字
        uilabel(radiationPanel, 'Text', '说明：阴影时长计算不需要云量数据', ...
               'Position', [10, y_pos, 300, 18], 'FontSize', 9, 'FontColor', [0.6, 0.6, 0.6]);
        
        y_pos = y_pos - 20;
        if y_pos > 10
            uilabel(radiationPanel, 'Text', '提示：可使用上方太阳轨迹计算结果作为太阳位置输入', ...
                   'Position', [10, y_pos, 320, 18], 'FontSize', 9, 'FontColor', [0.6, 0.6, 0.6]);
        end
    end
    
    % 保存控件句柄
    appData = guidata(hFig);
    appData.handles.latSpin = hLatSpin;
    appData.handles.lonSpin = hLonSpin;
    appData.handles.yearSpin = hYearSpin;
    appData.handles.sunTrackBtn = hSunTrackBtn;
    appData.handles.exportSunBtn = hExportSunBtn;
    appData.handles.demEdit = hDEMEdit;
    appData.handles.sunEdit = hSunEdit;
    appData.handles.cloudEdit = hCloudEdit;
    appData.handles.outputEdit = hOutputEdit;
    appData.handles.debugCheck = hDebugCheck;
    appData.handles.directSpin = hDirectSpin;
    appData.handles.diffuseSpin = hDiffuseSpin;
    appData.handles.albedoSpin = hAlbedoSpin;
    appData.handles.calcBtn = hCalcBtn;
    appData.handles.viewBtn = hViewBtn;
    appData.handles.resetBtn = hResetBtn;
    appData.handles.shadowBtn = hShadowBtn;
    appData.handles.viewShadowBtn = hViewShadowBtn;
    
    %% 右侧面板 - 状态日志和使用说明
    rightPanel = uipanel(hFig, 'Title', '状态日志和使用说明', ...
                        'Position', [leftPanelWidth + 2*margin, margin, rightPanelWidth, panelHeight], ...
                        'FontWeight', 'bold', 'FontSize', 10);
    
    % 计算两个子面板的高度（2/3 和 1/3 分配，为标题留空间）
    titleSpace = 30;  % 为面板标题留出的空间
    availableHeight = panelHeight - titleSpace;
    
    statusPanelHeight = round(availableHeight * 0.65);  % 状态日志占65%
    helpPanelHeight = availableHeight - statusPanelHeight - 10;  % 使用说明占剩余部分
    
    %% 状态日志区域
    statusPanel = uipanel(rightPanel, 'Title', '状态日志', ...
                         'Position', [5, helpPanelHeight + 15, rightPanelWidth - 10, statusPanelHeight], ...
                         'FontWeight', 'bold', 'FontSize', 9);
    
    % 状态列表框，为面板标题留出空间
    hStatusList = uilistbox(statusPanel, 'Position', [5, 5, rightPanelWidth - 20, statusPanelHeight - 30], ...
                           'Items', cell(0,1), ...
                           'FontName', 'FixedWidth', 'FontSize', 9);
    
    %% 使用说明区域
    helpPanel = uipanel(rightPanel, 'Title', '使用说明', ...
                       'Position', [5, 5, rightPanelWidth - 10, helpPanelHeight], ...
                       'FontWeight', 'bold', 'FontSize', 9);
    
    helpText = {
        '=== 使用指南 ===';
        '';
        '【太阳运动轨迹计算】';
        '• 设置纬度、经度和年份参数';
        '• 点击"计算太阳轨迹"生成全年太阳运动轨迹';
        '• 可导出太阳位置数据用于地表辐射量计算';
        '';
        '【地表辐射量计算】';
        '• 太阳辐射计算：需要DEM + 太阳位置 + 云量数据';
        '• 阴影时长分析：只需DEM + 太阳位置数据';
        '• 设置计算参数，选择输出目录';
        '• 时间间隔固定为0.5小时';
        '';
        '【操作流程】';
        '1. 计算太阳轨迹并导出位置数据（可选）';
        '2. 选择相应的输入文件和输出目录';
        '3. 执行太阳辐射计算或阴影时长分析';
        '';
        '注意：各功能模块相互独立，可单独运行'
    };
    
    % 使用说明文本框，为面板标题留出空间
    hHelpText = uitextarea(helpPanel, 'Position', [5, 5, rightPanelWidth - 20, helpPanelHeight - 30], ...
                          'Value', helpText, 'Editable', 'off', ...
                          'FontSize', 9);
    
    % 保存右侧面板控件句柄
    appData.handles.statusList = hStatusList;
    appData.handles.helpText = hHelpText;
    
    % 保存所有数据
    guidata(hFig, appData);
end

%% ===============================
%  太阳轨迹计算相关回调函数
%% ===============================

function updateSunTrackParam(hFig, paramName, value)
    appData = guidata(hFig);
    appData.sunTrack.(paramName) = value;
    guidata(hFig, appData);
    
    % 更新位置提示信息
    if strcmp(paramName, 'latitude') || strcmp(paramName, 'longitude')
        lat = appData.sunTrack.latitude;
        lon = appData.sunTrack.longitude;
        hemisphere = iif(lat >= 0, '北', '南');
        addStatus(hFig, sprintf('位置更新: %.2f°%s, %.2f°%s', abs(lat), hemisphere, abs(lon), iif(lon >= 0, '东', '西')));
    elseif strcmp(paramName, 'year')
        addStatus(hFig, sprintf('计算年份更新: %d', value));
    end
end

function calculateSunTrack(hFig)
    appData = guidata(hFig);
    
    if appData.isCalculating
        return;
    end
    
    % 设置计算状态
    appData.isCalculating = true;
    appData.handles.sunTrackBtn.Text = '计算中...';
    appData.handles.sunTrackBtn.Enable = 'off';
    guidata(hFig, appData);
    
    % 获取参数
    latitude = appData.sunTrack.latitude;
    longitude = appData.sunTrack.longitude;
    year = appData.sunTrack.year;
    
    addStatus(hFig, '==================');
    addStatus(hFig, sprintf('开始计算太阳轨迹: %.2f°, %.2f°, %d年', latitude, longitude, year));
    
    % 创建进度对话框
    progressDlg = uiprogressdlg(hFig, 'Title', '太阳轨迹计算', ...
                               'Message', '正在计算太阳运动轨迹...', ...
                               'Cancelable', 'off');
    
    try
        progressDlg.Value = 0.3;
        progressDlg.Message = '正在计算太阳位置...';
        
        % 根据纬度选择调用相应的函数
        if latitude >= 0
            addStatus(hFig, '检测到北半球位置，使用北半球太阳计算算法');
            
            % 检查北半球函数是否存在
            if ~exist('calculate_sun_position_North', 'file')
                error('未找到北半球太阳位置计算函数 calculate_sun_position_North.m，请确保该文件在MATLAB路径中');
            end
            
            sunAngles = calculate_sun_position_North(latitude, longitude, year);
        else
            addStatus(hFig, '检测到南半球位置，使用南半球太阳计算算法');
            
            % 检查南半球函数是否存在
            if ~exist('calculate_sun_position_South', 'file')
                error('未找到南半球太阳位置计算函数 calculate_sun_position_South.m，请确保该文件在MATLAB路径中');
            end
            
            sunAngles = calculate_sun_position_South(latitude, longitude, year);
        end
        
        progressDlg.Value = 0.8;
        progressDlg.Message = '保存计算结果...';
        
        % 保存结果到appData
        appData.sunAnglesResult = sunAngles;
        appData.handles.exportSunBtn.Enable = 'on';
         guidata(hFig, appData);  % ← 立即保存数据

        progressDlg.Value = 1;
        progressDlg.Message = '计算完成！';
        
        addStatus(hFig, sprintf('✓ 太阳轨迹计算完成！共计算了 %d 个时间点', length(sunAngles)));
        addStatus(hFig, '太阳轨迹分析图已生成，可点击"导出太阳位置"保存数据');
        addStatus(hFig, '==================');
        
        % 显示完成消息
        uialert(hFig, sprintf('太阳运动轨迹计算完成！\n\n计算参数：\n纬度: %.2f°\n经度: %.2f°\n年份: %d\n\n共生成 %d 个时间点的太阳位置数据\n\n太阳轨迹分析图已显示，可导出数据文件。', ...
                latitude, longitude, year, length(sunAngles)), ...
               '太阳轨迹计算完成', 'Icon', 'success');
        
    catch ME
        addStatus(hFig, sprintf('❌ 太阳轨迹计算失败: %s', ME.message));
        
        % 错误分析
        if contains(ME.message, 'calculate_sun_position')
            addStatus(hFig, '提示: 请确保太阳位置计算函数文件在MATLAB搜索路径中');
        end
        
        uialert(hFig, sprintf('太阳轨迹计算过程中发生错误：\n\n%s\n\n请查看状态日志了解详细信息。', ME.message), ...
               '计算错误', 'Icon', 'error');
    end
    
    % 关闭进度对话框
    close(progressDlg);
    
    % 恢复界面状态
    appData = guidata(hFig);
    appData.isCalculating = false;
    appData.handles.sunTrackBtn.Text = '计算太阳轨迹';
    appData.handles.sunTrackBtn.Enable = 'on';
    % 确保sunAnglesResult不会被覆盖，如果它存在的话
    guidata(hFig, appData);
end

function exportSunPosition(hFig)
    appData = guidata(hFig);
    
    if ~isfield(appData, 'sunAnglesResult') || isempty(appData.sunAnglesResult)
        uialert(hFig, '没有可导出的太阳位置数据，请先进行太阳轨迹计算。', '无数据');
        return;
    end
    
    try
        % 选择保存位置
        [file, path] = uiputfile({
            '*.txt', '文本文件 (*.txt)';
            '*.csv', 'CSV文件 (*.csv)';
            '*.mat', 'MATLAB数据文件 (*.mat)'
        }, '保存太阳位置数据');
        
        if file == 0
            return; % 用户取消了保存
        end
        
        fullPath = fullfile(path, file);
        [~, ~, ext] = fileparts(fullPath);
        
        sunAngles = appData.sunAnglesResult;
        
        if strcmpi(ext, '.mat')
            % 保存为MAT文件
            save(fullPath, 'sunAngles');
            addStatus(hFig, sprintf('太阳位置数据已保存为MAT文件: %s', file));
        else
            % 保存为文本文件
            fid = fopen(fullPath, 'w');
            if fid == -1
                error('无法创建文件: %s', fullPath);
            end
            
            % 写入表头
            if strcmpi(ext, '.csv')
                fprintf(fid, 'Date,Time,Elevation,Azimuth\n');
            else
                fprintf(fid, 'Elevation\tAzimuth\n');
            end
            
            % 写入数据
            for i = 1:length(sunAngles)
                if strcmpi(ext, '.csv')
                    fprintf(fid, '%s,%s,%.2f,%.2f\n', ...
                           sunAngles(i).Date, sunAngles(i).Time, ...
                           sunAngles(i).Elevation, sunAngles(i).Azimuth);
                else
                    % 简化格式，只包含高度角和方位角（与辐射计算兼容）
                    fprintf(fid, '%.2f\t%.2f\n', ...
                           sunAngles(i).Elevation, sunAngles(i).Azimuth);
                end
            end
            
            fclose(fid);
            addStatus(hFig, sprintf('太阳位置数据已保存为文本文件: %s', file));
        end
        
        % 显示成功消息
        uialert(hFig, sprintf('太阳位置数据导出成功！\n\n保存位置：%s\n\n数据格式：%s\n记录数：%d', ...
               fullPath, upper(ext(2:end)), length(sunAngles)), ...
               '导出成功', 'Icon', 'success');
        
    catch ME
        addStatus(hFig, sprintf('太阳位置数据导出失败: %s', ME.message));
        uialert(hFig, sprintf('导出过程中发生错误：\n%s', ME.message), '导出失败', 'Icon', 'error');
    end
end

%% ===============================
%  文件选择回调函数
%% ===============================

function browseDEM(hFig, editHandle)
    [file, path] = uigetfile({
        '*.tif;*.tiff', 'GeoTIFF文件 (*.tif, *.tiff)';
        '*.mat', 'MATLAB数据文件 (*.mat)';
        '*.img;*.bil', '其他栅格文件 (*.img, *.bil)';
        '*.*', '所有文件 (*.*)'
    }, '选择DEM高程数据文件');
    
    if file ~= 0
        fullPath = fullfile(path, file);
        editHandle.Value = fullPath;
        
        appData = guidata(hFig);
        appData.paths.dem = fullPath;
        guidata(hFig, appData);
        
        addStatus(hFig, sprintf('已选择DEM文件: %s', file));
        validateInputs(hFig);
    end
end

function browseSunPos(hFig, editHandle)
    [file, path] = uigetfile({
        '*.txt;*.csv;*.dat', '文本文件 (*.txt, *.csv, *.dat)';
        '*.*', '所有文件 (*.*)'
    }, '选择太阳位置数据文件');
    
    if file ~= 0
        fullPath = fullfile(path, file);
        editHandle.Value = fullPath;
        
        appData = guidata(hFig);
        appData.paths.sunpos = fullPath;
        guidata(hFig, appData);
        
        addStatus(hFig, sprintf('已选择太阳位置文件: %s', file));
        validateInputs(hFig);
    end
end

function browseCloud(hFig, editHandle)
    [file, path] = uigetfile({
        '*.csv', 'CSV文件 (*.csv)';
        '*.txt', '文本文件 (*.txt)';
        '*.*', '所有文件 (*.*)'
    }, '选择云量数据文件');
    
    if file ~= 0
        fullPath = fullfile(path, file);
        editHandle.Value = fullPath;
        
        appData = guidata(hFig);
        appData.paths.cloud = fullPath;
        guidata(hFig, appData);
        
        addStatus(hFig, sprintf('已选择云量数据文件: %s', file));
        validateInputs(hFig);
    end
end

function browseOutput(hFig, editHandle)
    path = uigetdir('', '选择输出目录');
    if path ~= 0
        editHandle.Value = path;
        
        appData = guidata(hFig);
        appData.paths.output = path;
        guidata(hFig, appData);
        
        addStatus(hFig, sprintf('已设置输出目录: %s', path));
        validateInputs(hFig);
    end
end

%% ===============================
%  参数更新回调函数 - 修复版本
%% ===============================

function updateDebugMode(hFig, value)
    appData = guidata(hFig);
    appData.params.debug = value;
    guidata(hFig, appData);
    
    if value
        addStatus(hFig, '已启用调试模式: 将生成详细可视化结果');
    else
        addStatus(hFig, '已禁用调试模式: 仅生成基本结果文件');
    end
end

function updateParam(hFig, paramName, value)
    appData = guidata(hFig);
    
    % 更新参数结构体
    appData.params.(paramName) = value;
    
    % 同时更新界面控件的值（确保同步）
    switch paramName
        case 'direct'
            appData.handles.directSpin.Value = value;
        case 'diffuse'
            appData.handles.diffuseSpin.Value = value;
        case 'albedo'
            appData.handles.albedoSpin.Value = value;
    end
    
    guidata(hFig, appData);
    
    % 显示更新信息，包含单位
    switch paramName
        case 'direct'
            addStatus(hFig, sprintf('直射辐射更新: %.1f W/m²', value));
        case 'diffuse'
            addStatus(hFig, sprintf('散射辐射更新: %.1f W/m²', value));
        case 'albedo'
            addStatus(hFig, sprintf('地表反照率更新: %.2f', value));
        case 'interval'
            addStatus(hFig, sprintf('时间间隔更新: %.1f 小时', value));
    end
end

function validateInputs(hFig)
    appData = guidata(hFig);
    
    % 检查太阳辐射计算所需的所有必需路径
    isRadiationValid = ~isempty(appData.paths.dem) && exist(appData.paths.dem, 'file') && ...
                      ~isempty(appData.paths.sunpos) && exist(appData.paths.sunpos, 'file') && ...
                      ~isempty(appData.paths.cloud) && exist(appData.paths.cloud, 'file') && ...
                      ~isempty(appData.paths.output);
    
    % 检查阴影时长计算所需的路径（不需要云量数据）
    isShadowValid = ~isempty(appData.paths.dem) && exist(appData.paths.dem, 'file') && ...
                   ~isempty(appData.paths.sunpos) && exist(appData.paths.sunpos, 'file') && ...
                   ~isempty(appData.paths.output);
    
    % 更新计算按钮状态
    if isRadiationValid
        appData.handles.calcBtn.Enable = 'on';
        addStatus(hFig, '✓ 太阳辐射计算输入文件已准备就绪');
    else
        appData.handles.calcBtn.Enable = 'off';
    end
    
    % 更新阴影时长计算按钮状态
    if isShadowValid
        appData.handles.shadowBtn.Enable = 'on';
        addStatus(hFig, '✓ 阴影时长计算输入文件已准备就绪');
    else
        appData.handles.shadowBtn.Enable = 'off';
    end
    
    guidata(hFig, appData);
end

%% ===============================
%  计算执行回调函数 - 修复版本
%% ===============================

function startCalculation(hFig)
    appData = guidata(hFig);
    if appData.isCalculating
        return;
    end
    
    % 设置计算状态
    appData.isCalculating = true;
    appData.handles.calcBtn.Text = '计算中...';
    appData.handles.calcBtn.Enable = 'off';
    appData.handles.shadowBtn.Enable = 'off';
    guidata(hFig, appData);
    
    addStatus(hFig, '==================');
    addStatus(hFig, '开始太阳辐射计算...');
    
    % 创建进度对话框
    progressDlg = uiprogressdlg(hFig, 'Title', '太阳辐射计算', ...
                               'Message', '正在初始化...', ...
                               'Cancelable', 'off');
    
    try
        % 获取路径参数
        dem_path = appData.paths.dem;
        sunpos_file = appData.paths.sunpos;
        cloud_data_file = appData.paths.cloud;
        output_dir = appData.paths.output;
        debug_mode = appData.params.debug;
        
        % 获取计算参数 - 直接从界面控件读取当前值
        custom_params = struct();
        custom_params.direct = appData.handles.directSpin.Value;    % 从界面控件读取
        custom_params.diffuse = appData.handles.diffuseSpin.Value;  % 从界面控件读取
        custom_params.albedo = appData.handles.albedoSpin.Value;    % 从界面控件读取
        custom_params.interval = appData.params.interval;            % 时间间隔固定为0.5
        
        % 显示使用的参数
        addStatus(hFig, sprintf('使用参数: 直射=%.1f W/m², 散射=%.1f W/m², 反照率=%.2f, 时间间隔=%.1f h', ...
                  custom_params.direct, custom_params.diffuse, custom_params.albedo, custom_params.interval));
        
        % 记录到日志
        fprintf('\n=== GUI传递的参数 ===\n');
        fprintf('  直射辐射: %.1f W/m²\n', custom_params.direct);
        fprintf('  散射辐射: %.1f W/m²\n', custom_params.diffuse);
        fprintf('  地表反照率: %.2f\n', custom_params.albedo);
        fprintf('  时间间隔: %.1f 小时\n', custom_params.interval);
        fprintf('===================\n\n');
        
        % 检查主计算函数
        if ~exist('calculate_radiation_pro', 'file')
            error('未找到主计算函数 calculate_radiation_pro.m，请确保该文件在MATLAB路径中');
        end
        
        % 模拟计算进度...
        progressDlg.Value = 0.7;
        progressDlg.Message = '计算太阳辐射...';
        
        % 调用主计算函数 - 传入自定义参数！
        calculate_radiation_pro(dem_path, sunpos_file, cloud_data_file, output_dir, debug_mode, custom_params);
        
        progressDlg.Value = 1;
        progressDlg.Message = '计算完成！';
        addStatus(hFig, '✓ 太阳辐射计算成功完成！');
        
        % 保存输出路径
        appData.lastRadiationOutputDir = output_dir;
        appData.handles.viewBtn.Enable = 'on';
        guidata(hFig, appData);  % 立即保存数据避免被覆盖

        addStatus(hFig, sprintf('结果已保存到: %s', output_dir));
        addStatus(hFig, '==================');
        
        % 显示完成消息
        uialert(hFig, sprintf('太阳辐射计算已完成！\n\n结果保存在：\n%s\n\n点击"查看辐射结果"按钮浏览输出文件。', output_dir), ...
               '计算完成', 'Icon', 'success');
        
    catch ME
        addStatus(hFig, sprintf('❌ 太阳辐射计算失败: %s', ME.message));
        
        % 错误分析
        if contains(ME.message, 'geotiff')
            addStatus(hFig, '提示: 如果是GeoTIFF读取问题，请尝试将DEM转换为.mat格式');
        elseif contains(ME.message, 'calculate_radiation_pro')
            addStatus(hFig, '提示: 请确保主计算函数文件在MATLAB搜索路径中');
        end
        
        uialert(hFig, sprintf('太阳辐射计算过程中发生错误：\n\n%s\n\n请查看状态日志了解详细信息。', ME.message), ...
               '计算错误', 'Icon', 'error');
    end

    
    % 关闭进度对话框
    close(progressDlg);
    
    % 恢复界面状态
    appData = guidata(hFig);
    appData.isCalculating = false;
    appData.handles.calcBtn.Text = '开始辐射计算';
    appData.handles.calcBtn.Enable = 'on';
    
    % 重新验证输入以启用相应按钮
    validateInputs(hFig);
    guidata(hFig, appData);
end

function startShadowCalculation(hFig)
    appData = guidata(hFig);
    
    if appData.isCalculating
        return;
    end
    
    % 设置计算状态
    appData.isCalculating = true;
    appData.handles.shadowBtn.Text = '计算中...';
    appData.handles.shadowBtn.Enable = 'off';
    appData.handles.calcBtn.Enable = 'off';
    guidata(hFig, appData);
    
    addStatus(hFig, '==================');
    addStatus(hFig, '开始地形阴影时长计算...');
    
    % 创建进度对话框
    progressDlg = uiprogressdlg(hFig, 'Title', '阴影时长计算', ...
                               'Message', '正在初始化...', ...
                               'Cancelable', 'off');
    
   try
        % 获取参数
        dem_path = appData.paths.dem;
        sunpos_file = appData.paths.sunpos;
        output_dir = appData.paths.output;
        debug_mode = appData.params.debug;
        
        % 获取自定义参数（虽然阴影计算可能不需要所有参数）
        custom_params = struct();
        custom_params.direct = appData.handles.directSpin.Value;
        custom_params.diffuse = appData.handles.diffuseSpin.Value;
        custom_params.albedo = appData.handles.albedoSpin.Value;
        custom_params.interval = appData.params.interval;
        
        % 检查阴影计算函数
        if ~exist('calculate_shadow_duration', 'file')
            error('未找到阴影时长计算函数 calculate_shadow_duration.m');
        end
        
        % 模拟计算进度
        progressDlg.Value = 0.1;
        progressDlg.Message = '读取DEM数据...';
        addStatus(hFig, '正在读取DEM数据...');
        pause(0.5);
        
        progressDlg.Value = 0.3;
        progressDlg.Message = '计算地形参数...';
        addStatus(hFig, '正在计算坡度和坡向...');
        pause(0.5);
        
        progressDlg.Value = 0.5;
        progressDlg.Message = '计算阴影分布...';
        addStatus(hFig, '正在计算各时间点的阴影分布...');
        pause(0.5);
        
        progressDlg.Value = 0.8;
        progressDlg.Message = '统计阴影时长...';
        addStatus(hFig, '正在统计累积阴影时长...');
        
        % 调用阴影时长计算函数
        if nargin('calculate_shadow_duration') >= 5
            calculate_shadow_duration(dem_path, sunpos_file, output_dir, debug_mode, custom_params);
        else
            calculate_shadow_duration(dem_path, sunpos_file, output_dir, debug_mode);
        end
        
        progressDlg.Value = 1;
        progressDlg.Message = '计算完成！';
        addStatus(hFig, '✓ 阴影时长计算成功完成！');
        
        % 保存输出路径
        appData.lastShadowOutputDir = output_dir;
        appData.handles.viewShadowBtn.Enable = 'on';
        guidata(hFig, appData);  % 立即保存数据避免被覆盖

        addStatus(hFig, sprintf('阴影分析结果已保存到: %s', output_dir));
        addStatus(hFig, '==================');
        
        % 显示完成消息
        uialert(hFig, sprintf('地形阴影时长计算已完成！\n\n结果保存在：\n%s\n\n点击"查看阴影结果"按钮浏览输出文件。', output_dir), ...
               '阴影计算完成', 'Icon', 'success');
        
    catch ME
        addStatus(hFig, sprintf('❌ 阴影时长计算失败: %s', ME.message));
        
        % 错误分析
        if contains(ME.message, 'geotiff')
            addStatus(hFig, '提示: 如果是GeoTIFF读取问题，请尝试将DEM转换为.mat格式');
        elseif contains(ME.message, 'calculate_shadow_duration')
            addStatus(hFig, '提示: 请确保阴影计算函数文件在MATLAB搜索路径中');
        end
        
        uialert(hFig, sprintf('阴影时长计算过程中发生错误：\n\n%s\n\n请查看状态日志了解详细信息。', ME.message), ...
               '计算错误', 'Icon', 'error');
    end
    
    % 关闭进度对话框
    close(progressDlg);
    
    % 恢复界面状态
    appData = guidata(hFig);
    appData.isCalculating = false;
    appData.handles.shadowBtn.Text = '计算阴影时长';
    appData.handles.shadowBtn.Enable = 'on';
    
    % 重新验证输入以启用相应按钮
    validateInputs(hFig);
    guidata(hFig, appData);
end

%% ===============================
%  界面控制函数 - 修复版本
%% ===============================

function resetGUI(hFig)
    appData = guidata(hFig);
    
    % 重置路径
    appData.paths = struct('dem', '', 'sunpos', '', 'cloud', '', 'output', '');
    
    % 重置界面
    appData.handles.demEdit.Value = '';
    appData.handles.sunEdit.Value = '';
    appData.handles.cloudEdit.Value = '';
    appData.handles.outputEdit.Value = '';
    
    % 重置参数 - 确保与默认值一致
    appData.handles.debugCheck.Value = false;
    appData.handles.directSpin.Value = 194.1;    % 修正：确保是194.1
    appData.handles.diffuseSpin.Value = 79.9;    % 确认：79.9
    appData.handles.albedoSpin.Value = 0.3;      % 确认：0.3
    
    % 重置太阳轨迹参数为默认值（兰州）
    appData.handles.latSpin.Value = 36.03;
    appData.handles.lonSpin.Value = 103.73;
    appData.handles.yearSpin.Value = 2024;
    
    % 重置参数结构体 - 确保与界面值一致
    appData.params = struct('direct', 194.1, 'diffuse', 79.9, 'albedo', 0.3, 'interval', 0.5, 'debug', false);
    appData.sunTrack = struct('latitude', 36.03, 'longitude', 103.73, 'year', 2024);
    
    % 重置按钮状态
    appData.handles.calcBtn.Enable = 'off';
    appData.handles.viewBtn.Enable = 'off';
    appData.handles.shadowBtn.Enable = 'off';
    appData.handles.viewShadowBtn.Enable = 'off';
    appData.handles.exportSunBtn.Enable = 'off';
    
    % 清空状态日志
    appData.handles.statusList.Items = cell(0,1);
    
    % 清空太阳角度结果
    if isfield(appData, 'sunAnglesResult')
        appData = rmfield(appData, 'sunAnglesResult');
    end
    
    guidata(hFig, appData);
    
    addStatus(hFig, '界面已重置，所有参数恢复默认值');
end

function viewResults(hFig)
    appData = guidata(hFig);
    
    if ~isfield(appData, 'lastRadiationOutputDir') || isempty(appData.lastRadiationOutputDir) || ~exist(appData.lastRadiationOutputDir, 'dir')
        uialert(hFig, '没有找到太阳辐射计算结果，请先执行计算。', '无结果');
        return;
    end
    
    try
        outputDir = appData.lastRadiationOutputDir;
        
        % 打开文件管理器
        if ispc
            winopen(outputDir);
        elseif ismac
            system(['open "' outputDir '"']);
        else
            system(['xdg-open "' outputDir '"']);
        end
        
        addStatus(hFig, '已在文件管理器中打开太阳辐射结果目录');
        
        % 显示文件列表
        files = dir(fullfile(outputDir, '*.*'));
        files = files(~[files.isdir]);
        
        addStatus(hFig, '=== 太阳辐射计算结果文件列表 ===');
        for i = 1:length(files)
            fileSize = files(i).bytes / 1024;
            if fileSize > 1024
                sizeStr = sprintf('%.1f MB', fileSize/1024);
            else
                sizeStr = sprintf('%.1f KB', fileSize);
            end
            addStatus(hFig, sprintf('%s (%s)', files(i).name, sizeStr));
        end
        addStatus(hFig, '==================');
        
    catch ME
        addStatus(hFig, sprintf('打开太阳辐射结果目录失败: %s', ME.message));
        uialert(hFig, sprintf('无法打开结果目录：\n%s', ME.message), '打开失败');
    end
end

function viewShadowResults(hFig)
    appData = guidata(hFig);
    
    if ~isfield(appData, 'lastShadowOutputDir') || isempty(appData.lastShadowOutputDir) || ~exist(appData.lastShadowOutputDir, 'dir')
        uialert(hFig, '没有找到阴影时长计算结果，请先执行阴影时长计算。', '无结果');
        return;
    end
    
    try
        outputDir = appData.lastShadowOutputDir;
        
        % 打开文件管理器
        if ispc
            winopen(outputDir);
        elseif ismac
            system(['open "' outputDir '"']);
        else
            system(['xdg-open "' outputDir '"']);
        end
        
        addStatus(hFig, '已在文件管理器中打开阴影时长分析结果目录');
        
        % 显示阴影相关文件列表
        files = dir(fullfile(outputDir, '*shadow*'));
        if isempty(files)
            files = dir(fullfile(outputDir, '*.*'));
            files = files(~[files.isdir]);
        end
        
        addStatus(hFig, '=== 阴影时长分析结果文件列表 ===');
        for i = 1:length(files)
            fileSize = files(i).bytes / 1024;
            if fileSize > 1024
                sizeStr = sprintf('%.1f MB', fileSize/1024);
            else
                sizeStr = sprintf('%.1f KB', fileSize);
            end
            addStatus(hFig, sprintf('%s (%s)', files(i).name, sizeStr));
        end
        addStatus(hFig, '==================');
        
    catch ME
        addStatus(hFig, sprintf('打开阴影时长结果目录失败: %s', ME.message));
        uialert(hFig, sprintf('无法打开结果目录：\n%s', ME.message), '打开失败');
    end
end

%% ===============================
%  辅助函数
%% ===============================

function addStatus(hFig, message)
    try
        appData = guidata(hFig);
        
        % 添加时间戳
        timeStr = datestr(now, 'HH:MM:SS');
        fullMessage = sprintf('[%s] %s', timeStr, message);
        
        % 获取当前状态列表，确保安全的数组操作
        currentItems = appData.handles.statusList.Items;
        
        % 确保currentItems是正确的cell数组格式
        if isempty(currentItems)
            % 如果为空，创建新的cell数组
            newItems = {fullMessage};
        else
            % 确保是cell数组
            if ~iscell(currentItems)
                currentItems = {currentItems};
            end
            
            % 确保是列向量
            if size(currentItems, 2) > 1
                currentItems = currentItems(:);
            end
            
            % 安全地添加新消息
            newItems = [currentItems; {fullMessage}];
        end
        
        % 限制最大条目数
        if length(newItems) > 100
            newItems = newItems(end-99:end);
        end
        
        % 更新显示
        appData.handles.statusList.Items = newItems;
        
        % 滚动到底部
        if ~isempty(newItems)
            appData.handles.statusList.Value = newItems{end};
        end
        
        % 立即刷新界面
        drawnow;
        
    catch ME
        % 如果状态更新失败，在命令窗口显示
        timeStr = datestr(now, 'HH:MM:SS');
        fprintf('[%s] %s\n', timeStr, message);
        fprintf('状态更新失败: %s\n', ME.message);
    end
end

function result = iif(condition, trueValue, falseValue)
    if condition
        result = trueValue;
    else
        result = falseValue;
    end
end

function closeApp(hFig, ~)
    try
        appData = guidata(hFig);
        if appData.isCalculating
            choice = uiconfirm(hFig, '计算正在进行中，确定要关闭吗？', '确认关闭', ...
                              'Options', {'是', '否'}, 'DefaultOption', 2);
            if strcmp(choice, '否')
                return;
            end
        end
    catch
        % 如果获取数据失败，直接关闭
    end
    
    delete(hFig);
    fprintf('太阳辐射计算器已关闭。\n');
end

end