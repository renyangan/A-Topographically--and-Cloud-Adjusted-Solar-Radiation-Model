function calculate_radiation_pro(dem_path, sunpos_file, cloud_data_file, output_dir, debug_mode, custom_params)
% ===============================================================================
% 【完整版】计算地形太阳辐射模型
% ===============================================================================
% 输入参数:
%   dem_path: DEM文件路径
%   sunpos_file: 太阳位置数据文件（两列：高度角 方位角）
%   cloud_data_file: 每日云量数据文件（CSV或TXT格式）
%   output_dir: 输出目录
%   debug_mode: 调试模式 (可选，默认为false)
%   custom_params: 自定义参数结构体 (可选，包含 direct, diffuse, albedo, interval)
%
% 云量数据文件格式要求：
%   CSV文件或TXT文件，必须包含以下列：
%   - date: 日期 (YYYY-MM-DD 格式)
%   - total_cloud: 总云量 (0-100%)  
%   示例文件内容：
%   date,total_cloud
%   2024-01-01,62.9
%   2024-01-02,69.1
%   
%   使用自定义参数
%   params = struct('direct', 250, 'diffuse', 100, 'albedo', 0.25, 'interval', 0.5);
%   calculate_radiation_pro('terrain.tif', 'sunposition.txt', 'cloud.csv', 'results/', true, params)

% 参数验证和日志记录
if nargin >= 6 && ~isempty(custom_params)
    fprintf('\n=== 接收到的自定义参数 ===\n');
    fprintf('直射辐射: %.1f W/m²\n', custom_params.direct);
    fprintf('散射辐射: %.1f W/m²\n', custom_params.diffuse);
    fprintf('地表反照率: %.2f\n', custom_params.albedo);
    fprintf('时间间隔: %.1f 小时\n', custom_params.interval);
    fprintf('========================\n\n');
    
    % 参数合理性检查
    if custom_params.albedo < 0 || custom_params.albedo > 1
        warning('地表反照率超出合理范围(0-1)，将限制在有效范围内');
        custom_params.albedo = max(0, min(1, custom_params.albedo));
    end
    
    if custom_params.direct < 0
        warning('直射辐射不能为负值，设置为0');
        custom_params.direct = 0;
    end
    
    if custom_params.diffuse < 0
        warning('散射辐射不能为负值，设置为0');
        custom_params.diffuse = 0;
    end
end

% 设置调试模式
if nargin < 5
    debug_mode = false;
end

% 参数检查 - 云量数据文件现在是必需的
if nargin < 3
    error('缺少必需参数！正确调用格式：calculate_radiation_pro(dem_path, sunpos_file, cloud_data_file, output_dir, debug_mode, custom_params)');
end

if ~exist(cloud_data_file, 'file')
    error('云量数据文件不存在: %s', cloud_data_file);
end

%% 1. 初始化和数据读取
% 创建输出目录（如果不存在）
if ~exist(output_dir, 'dir')
    mkdir(output_dir);
end

% 打开日志文件
log_file = fullfile(output_dir, 'radiation_calculation_with_cloud.log');
log_fid = fopen(log_file, 'w');
if log_fid == -1
    warning('无法创建日志文件');
    log_fid = 1; % 使用标准输出
end

fprintf(log_fid, '====== 地形太阳辐射计算日志（集成云量数据）======\n');
fprintf(log_fid, '计算时间: %s\n', datestr(now));
fprintf(log_fid, 'DEM文件: %s\n', dem_path);
fprintf(log_fid, '太阳位置文件: %s\n', sunpos_file);
fprintf(log_fid, '云量数据文件: %s\n', cloud_data_file);

% ===============================================================================
% 【修改后的云量数据读取功能】- 支持CSV和TXT文件
% ===============================================================================
fprintf('读取云量数据文件...\n');
fprintf(log_fid, '开始读取云量数据...\n');

try
    % 获取文件扩展名以确定文件类型
    [~, ~, file_ext] = fileparts(cloud_data_file);
    file_ext = lower(file_ext);
    
    % 根据文件类型选择读取方法
    if strcmp(file_ext, '.csv')
        % CSV文件读取（使用逗号分隔符）
        fprintf('检测到CSV格式文件，使用逗号分隔符读取...\n');
        fprintf(log_fid, '检测到CSV格式文件，使用逗号分隔符读取...\n');
        
        if exist('readtable', 'file')
            cloud_table = readtable(cloud_data_file);
        else
            % 兼容旧版本MATLAB - CSV格式
            cloud_data_raw = dlmread(cloud_data_file, ',', 1, 0);
            cloud_table = table();
            cloud_table.date = cellstr(num2str(cloud_data_raw(:,1)));
            cloud_table.total_cloud = cloud_data_raw(:,2);
        end
        
    elseif strcmp(file_ext, '.txt')
        % TXT文件读取（使用制表符或空格分隔符）
        fprintf('检测到TXT格式文件，尝试多种分隔符读取...\n');
        fprintf(log_fid, '检测到TXT格式文件，尝试多种分隔符读取...\n');
        
        if exist('readtable', 'file')
            % 首先尝试制表符分隔
            try
                cloud_table = readtable(cloud_data_file, 'Delimiter', '\t');
                fprintf('成功使用制表符分隔符读取TXT文件\n');
                fprintf(log_fid, '成功使用制表符分隔符读取TXT文件\n');
            catch
                % 如果制表符失败，尝试空格分隔
                try
                    cloud_table = readtable(cloud_data_file, 'Delimiter', ' ');
                    fprintf('成功使用空格分隔符读取TXT文件\n');
                    fprintf(log_fid, '成功使用空格分隔符读取TXT文件\n');
                catch
                    % 如果都失败，尝试逗号分隔（某些TXT文件可能使用逗号）
                    cloud_table = readtable(cloud_data_file, 'Delimiter', ',');
                    fprintf('成功使用逗号分隔符读取TXT文件\n');
                    fprintf(log_fid, '成功使用逗号分隔符读取TXT文件\n');
                end
            end
        else
            % 兼容旧版本MATLAB - TXT格式
            try
                % 尝试制表符分隔
                cloud_data_raw = dlmread(cloud_data_file, '\t', 1, 0);
                fprintf('成功使用制表符分隔符读取TXT文件（旧版本MATLAB）\n');
                fprintf(log_fid, '成功使用制表符分隔符读取TXT文件（旧版本MATLAB）\n');
            catch
                try
                    % 尝试空格分隔（使用textscan）
                    fid = fopen(cloud_data_file, 'r');
                    % 跳过标题行
                    fgetl(fid);
                    % 读取数据
                    data_cell = textscan(fid, '%s %f', 'Delimiter', ' ', 'MultipleDelimsAsOne', true);
                    fclose(fid);
                    cloud_data_raw = [datenum(data_cell{1}), data_cell{2}];
                    fprintf('成功使用空格分隔符读取TXT文件（旧版本MATLAB）\n');
                    fprintf(log_fid, '成功使用空格分隔符读取TXT文件（旧版本MATLAB）\n');
                catch
                    % 最后尝试逗号分隔
                    cloud_data_raw = dlmread(cloud_data_file, ',', 1, 0);
                    fprintf('成功使用逗号分隔符读取TXT文件（旧版本MATLAB）\n');
                    fprintf(log_fid, '成功使用逗号分隔符读取TXT文件（旧版本MATLAB）\n');
                end
            end
            
            % 创建table结构
            cloud_table = table();
            cloud_table.date = cellstr(num2str(cloud_data_raw(:,1)));
            cloud_table.total_cloud = cloud_data_raw(:,2);
        end
        
    else
        % 未知文件格式，尝试按CSV格式读取
        fprintf('未知文件格式（%s），尝试按CSV格式读取...\n', file_ext);
        fprintf(log_fid, '未知文件格式（%s），尝试按CSV格式读取...\n', file_ext);
        
        if exist('readtable', 'file')
            cloud_table = readtable(cloud_data_file);
        else
            % 兼容旧版本MATLAB
            cloud_data_raw = dlmread(cloud_data_file, ',', 1, 0);
            cloud_table = table();
            cloud_table.date = cellstr(num2str(cloud_data_raw(:,1)));
            cloud_table.total_cloud = cloud_data_raw(:,2);
        end
    end
    
    % 检查必需的列是否存在
    required_columns = {'date', 'total_cloud'};
    table_columns = cloud_table.Properties.VariableNames;
    
    for i = 1:length(required_columns)
        if ~any(strcmpi(table_columns, required_columns{i}))
            error('云量数据文件缺少必需的列: %s', required_columns{i});
        end
    end
    
    % 转换日期格式（如果需要）
    if iscell(cloud_table.date)
        % 如果日期是字符串格式，尝试转换
        try
            cloud_table.date = datetime(cloud_table.date, 'InputFormat', 'yyyy-MM-dd');
        catch
            fprintf('警告: 日期格式转换失败，使用原始格式\n');
        end
    end
    
    % 检查云量数据范围并修正
    invalid_cloud = cloud_table.total_cloud < 0 | cloud_table.total_cloud > 100;
    if any(invalid_cloud)
        fprintf('警告: 发现 %d 个超出0-100%%范围的云量数据，将进行修正\n', sum(invalid_cloud));
        cloud_table.total_cloud = max(0, min(100, cloud_table.total_cloud));
    end
    
    % 输出云量数据统计
    fprintf('成功读取云量数据: %d 天\n', height(cloud_table));
    if isdatetime(cloud_table.date)
        fprintf('云量数据时间范围: %s 至 %s\n', ...
                datestr(min(cloud_table.date)), datestr(max(cloud_table.date)));
    end
    fprintf('平均云量: %.1f%% (范围: %.1f%% - %.1f%%)\n', ...
            mean(cloud_table.total_cloud), min(cloud_table.total_cloud), max(cloud_table.total_cloud));
    
    fprintf(log_fid, '成功读取云量数据: %d 天\n', height(cloud_table));
    fprintf(log_fid, '平均云量: %.1f%%\n', mean(cloud_table.total_cloud));
    fprintf(log_fid, '云量范围: %.1f%% - %.1f%%\n', min(cloud_table.total_cloud), max(cloud_table.total_cloud));
    
catch ME
    error('读取云量数据失败: %s\n请检查文件格式：\n- CSV文件：需要包含date和total_cloud列，使用逗号分隔\n- TXT文件：需要包含date和total_cloud列，使用制表符、空格或逗号分隔', ME.message);
end

% 读取DEM数据
try
    [dem, R] = geotiffread(dem_path);
    % 将DEM转换为double类型，避免整数计算问题
    dem = double(dem);
    
    % 处理无效值（通常DEM中用-32768或-9999表示）
    if any(dem(:) < -1000)
        nodata_mask = dem < -1000;
        fprintf(log_fid, '发现%d个无效值（总体的%.2f%%）\n', ...
            sum(nodata_mask(:)), 100*sum(nodata_mask(:))/numel(dem));
        dem(nodata_mask) = NaN;
    end
    
    [rows, cols] = size(dem);
    fprintf(log_fid, '成功读取DEM数据: %d×%d\n', rows, cols);
    fprintf('成功读取DEM数据: %d×%d\n', rows, cols);
catch ME
    error('读取DEM数据失败: %s', ME.message);
end

% 读取太阳位置数据
try
    % 尝试读取数据，跳过可能的标题行
    sun_data = dlmread(sunpos_file, '', 1, 0);
    alt_az = array2table(sun_data, 'VariableNames', {'Altitude', 'Azimuth'});
    fprintf(log_fid, '成功读取太阳位置数据: %d 条记录\n', height(alt_az));
    fprintf('成功读取太阳位置数据: %d 条记录\n', height(alt_az));
catch ME
    error('读取太阳位置数据失败: %s', ME.message);
end

% 检查太阳位置数据特征，确认方位角定义
max_alt_idx = find(alt_az.Altitude == max(alt_az.Altitude), 1);
max_alt = alt_az.Altitude(max_alt_idx);
corr_azi = alt_az.Azimuth(max_alt_idx);
fprintf(log_fid, '太阳最高点: 高度角=%.2f°, 方位角=%.2f°\n', max_alt, corr_azi);
fprintf('太阳最高点: 高度角=%.2f°, 方位角=%.2f°\n', max_alt, corr_azi);

% 确认太阳方位角定义（北半球中午太阳在南方，方位角应接近180°）
if (corr_azi < 150 || corr_azi > 210) && max_alt > 20
    warning(['太阳位置数据可能存在方位角定义问题！中午太阳方位角=%.2f°，应接近180°。', ...
             '请检查太阳位置数据定义是否正确。'], corr_azi);
    fprintf(log_fid, 'WARNING: 太阳位置数据可能存在方位角定义问题！中午太阳方位角=%.2f°\n', corr_azi);
end

fprintf(log_fid, '总时间步数: %d\n\n', height(alt_az));

% ===============================================================================
% 【云量数据与太阳位置数据的时间匹配检查】
% ===============================================================================
fprintf('检查云量数据与太阳位置数据的时间匹配...\n');
fprintf(log_fid, '检查云量数据与太阳位置数据的时间匹配...\n');

total_sun_positions = height(alt_az);
if total_sun_positions > 366 * 24
    fprintf('太阳位置数据为小时级别（%d个时间点），云量数据为日级别\n', total_sun_positions);
    time_resolution = 'hourly';
elseif total_sun_positions > 366
    fprintf('太阳位置数据为小时级别（%d个时间点），云量数据为日级别\n', total_sun_positions);
    time_resolution = 'hourly';
else
    fprintf('太阳位置数据为日级别（%d个时间点），与云量数据匹配\n', total_sun_positions);
    time_resolution = 'daily';
end

fprintf(log_fid, '时间分辨率识别: %s\n', time_resolution);

%% 2. 计算地形参数
fprintf('\n====== 地形参数计算 ======\n');
fprintf(log_fid, '\n====== 地形参数计算 ======\n');

% 处理地理参考信息
if isa(R, 'map.rasterref.GeographicCellsReference') || isa(R, 'map.rasterref.MapCellsReference')
    geo_ref = R;
    fprintf('使用输入的地理参考信息\n');
    fprintf(log_fid, '使用输入的地理参考信息\n');
else
    if isfield(R, 'ProjectedCRS')
        geo_ref = maprefcells(R.RefMatrix, size(dem));
        fprintf('创建投影坐标系参考 (MapCellsReference)\n');
        fprintf(log_fid, '创建投影坐标系参考 (MapCellsReference)\n');
    else
        geo_ref = georefcells(R.RefMatrix, size(dem));
        fprintf('创建地理坐标系参考 (GeographicCellsReference)\n');
        fprintf(log_fid, '创建地理坐标系参考 (GeographicCellsReference)\n');
    end
end

% 输出DEM基本信息
valid_dem = dem(~isnan(dem));
fprintf('DEM尺寸: %d行 × %d列\n', size(dem, 1), size(dem, 2));
fprintf('DEM高程范围: %.2f - %.2f 米\n', min(valid_dem), max(valid_dem));
fprintf(log_fid, 'DEM尺寸: %d行 × %d列\n', size(dem, 1), size(dem, 2));
fprintf(log_fid, 'DEM高程范围: %.2f - %.2f 米\n', min(valid_dem), max(valid_dem));

% 计算坡度和坡向 - 使用Horn方法
try
    % 从参考获取单元格大小
    if isa(geo_ref, 'map.rasterref.GeographicCellsReference')
        [lat_res, lon_res] = cellSize(geo_ref);
        cell_size_x = lon_res * 111320 * cos(deg2rad(mean(geo_ref.LatitudeLimits))); % 将度转换为米
        cell_size_y = lat_res * 111320; % 1度纬度约为111.32 km
    else
        [cell_size_x, cell_size_y] = cellSize(geo_ref);
    end
    
    % 使用Horn方法计算梯度（3x3窗口）
    [fx, fy] = gradient_horn(dem, cell_size_x, cell_size_y);
    
    % 计算坡度（度）
    slope = atand(sqrt(fx.^2 + fy.^2));
    
    % 计算坡向（度，0=北方，顺时针增加）
    aspect = mod(atan2d(-fx, -fy), 360);
    
    fprintf('Horn方法计算坡度和坡向成功\n');
    fprintf(log_fid, 'Horn方法计算坡度和坡向成功\n');
catch ME
    fprintf('Horn方法失败，尝试替代方法\n');
    fprintf(log_fid, 'Horn方法失败，尝试替代方法: %s\n', ME.message);
    
    try
        % 使用简单梯度方法
        [fx, fy] = gradient(dem);
        
        % 计算坡度（度）
        slope = atand(sqrt(fx.^2 + fy.^2));
        
        % 计算坡向（度，0=北方，顺时针增加）
        aspect = mod(atan2d(-fx, -fy), 360);
        
        fprintf('简单梯度方法计算坡度和坡向成功\n');
        fprintf(log_fid, '简单梯度方法计算坡度和坡向成功\n');
    catch ME2
        error('所有坡度坡向计算方法都失败: %s', ME2.message);
    end
end

% 确保坡向值在0-360范围内
aspect = mod(aspect, 360);

% 修正负值坡度
if any(slope(:) < 0)
    fprintf('修正负值坡度\n');
    fprintf(log_fid, '修正负值坡度\n');
    slope = abs(slope);
end

% 检查不现实的坡度值
if max(slope(:)) > 90
    fprintf('警告: 发现坡度值 > 90°（最大值: %.2f°）。限制为90°。\n', max(slope(:)));
    fprintf(log_fid, '警告: 发现坡度值 > 90°（最大值: %.2f°）。限制为90°。\n', max(slope(:)));
    slope(slope > 90) = 90;
end

% 计算天空视野因子 (Sky View Factor)
svf = calculate_sky_view_factor(dem, slope);

% 输出地形统计信息
fprintf('坡度范围: %.2f° - %.2f°\n', min(slope(:)), max(slope(:)));
fprintf('坡向范围: %.2f° - %.2f°\n', min(aspect(:)), max(aspect(:)));
fprintf('天空视野因子范围: %.2f - %.2f\n', min(svf(~isnan(svf))), max(svf(~isnan(svf))));

fprintf(log_fid, '坡度范围: %.2f° - %.2f°\n', min(slope(:)), max(slope(:)));
fprintf(log_fid, '坡向范围: %.2f° - %.2f°\n', min(aspect(:)), max(aspect(:)));
fprintf(log_fid, '天空视野因子范围: %.2f - %.2f\n', min(svf(~isnan(svf))), max(svf(~isnan(svf))));

% 检查坡向分布
fprintf('\n检查坡向分布:\n');
fprintf(log_fid, '\n检查坡向分布:\n');

aspect_valid = aspect(~isnan(dem));
aspect_hist = histcounts(aspect_valid, 0:45:360);
aspect_range = {'北(337.5-22.5)', '东北(22.5-67.5)', '东(67.5-112.5)', ...
                '东南(112.5-157.5)', '南(157.5-202.5)', '西南(202.5-247.5)', ...
                '西(247.5-292.5)', '西北(292.5-337.5)'};

for i = 1:length(aspect_hist)
    percent = 100 * aspect_hist(i) / length(aspect_valid);
    fprintf('  %s: %d 像素 (%.2f%%)\n', aspect_range{i}, aspect_hist(i), percent);
    fprintf(log_fid, '  %s: %d 像素 (%.2f%%)\n', aspect_range{i}, aspect_hist(i), percent);
end

% 识别各个坡向区域（用于结果评估）
fprintf('\n定义坡向分区...\n');
fprintf(log_fid, '\n定义坡向分区...\n');

% 使用修正的坡向定义坡向区域
north_slope_mask = (aspect >= 337.5 | aspect < 22.5) & ~isnan(dem);
south_slope_mask = (aspect >= 157.5 & aspect < 202.5) & ~isnan(dem);
east_slope_mask = (aspect >= 67.5 & aspect < 112.5) & ~isnan(dem);
west_slope_mask = (aspect >= 247.5 & aspect < 292.5) & ~isnan(dem);

% 如果南坡或西坡像素为0，尝试扩大角度范围
if sum(south_slope_mask(:)) == 0 || sum(west_slope_mask(:)) == 0
    fprintf('检测到南坡或西坡像素为0，尝试扩大角度范围\n');
    fprintf(log_fid, '检测到南坡或西坡像素为0，尝试扩大角度范围\n');
    
    % 扩大角度范围
    north_slope_mask = (aspect >= 315 | aspect < 45) & ~isnan(dem);
    south_slope_mask = (aspect >= 135 & aspect < 225) & ~isnan(dem);
    east_slope_mask = (aspect >= 45 & aspect < 135) & ~isnan(dem);
    west_slope_mask = (aspect >= 225 & aspect < 315) & ~isnan(dem);
end

valid_pixels = sum(~isnan(dem(:)));
fprintf('北坡像元数量: %d (%.1f%%)\n', sum(north_slope_mask(:)), 100*sum(north_slope_mask(:))/valid_pixels);
fprintf('南坡像元数量: %d (%.1f%%)\n', sum(south_slope_mask(:)), 100*sum(south_slope_mask(:))/valid_pixels);
fprintf('东坡像元数量: %d (%.1f%%)\n', sum(east_slope_mask(:)), 100*sum(east_slope_mask(:))/valid_pixels);
fprintf('西坡像元数量: %d (%.1f%%)\n', sum(west_slope_mask(:)), 100*sum(west_slope_mask(:))/valid_pixels);

fprintf(log_fid, '北坡像元数量: %d (%.1f%%)\n', sum(north_slope_mask(:)), 100*sum(north_slope_mask(:))/valid_pixels);
fprintf(log_fid, '南坡像元数量: %d (%.1f%%)\n', sum(south_slope_mask(:)), 100*sum(south_slope_mask(:))/valid_pixels);
fprintf(log_fid, '东坡像元数量: %d (%.1f%%)\n', sum(east_slope_mask(:)), 100*sum(east_slope_mask(:))/valid_pixels);
fprintf(log_fid, '西坡像元数量: %d (%.1f%%)\n', sum(west_slope_mask(:)), 100*sum(west_slope_mask(:))/valid_pixels);

% 坡向分布合理性检查
directional_sum = sum(north_slope_mask(:)) + sum(south_slope_mask(:)) + ...
                  sum(east_slope_mask(:)) + sum(west_slope_mask(:));
directional_percent = 100 * directional_sum / valid_pixels;

fprintf('主要坡向区域占总有效像元的 %.1f%%\n', directional_percent);
fprintf(log_fid, '主要坡向区域占总有效像元的 %.1f%%\n', directional_percent);

if directional_percent < 40
    warning('主要坡向区域占比较低，可能表明坡向计算有问题或地形较为平坦');
    fprintf(log_fid, 'WARNING: 主要坡向区域占比较低，可能表明坡向计算有问题或地形较为平坦\n');
end

% 确保我们有北坡和南坡测试点
[north_test_i, north_test_j] = find_test_point(dem, slope, aspect, north_slope_mask);
[south_test_i, south_test_j] = find_test_point(dem, slope, aspect, south_slope_mask);

% 如果找不到测试点，发出警告
if isempty(north_test_i) || isempty(south_test_i)
    warning('无法找到合适的北坡或南坡测试点！');
    fprintf(log_fid, 'WARNING: 无法找到合适的北坡或南坡测试点！\n');
    
    % 使用备用方法找测试点
    if isempty(north_test_i) && sum(north_slope_mask(:)) > 0
        [north_test_i, north_test_j] = find(north_slope_mask, 1, 'first');
    end
    
    if isempty(south_test_i) && sum(south_slope_mask(:)) > 0
        [south_test_i, south_test_j] = find(south_slope_mask, 1, 'first');
    end
end

% 如果有测试点，输出其信息
if ~isempty(north_test_i)
    fprintf('北坡测试点: [%d,%d], 坡度=%.2f°, 坡向=%.2f°\n', ...
            north_test_i, north_test_j, slope(north_test_i, north_test_j), ...
            aspect(north_test_i, north_test_j));
    fprintf(log_fid, '北坡测试点: [%d,%d], 坡度=%.2f°, 坡向=%.2f°\n', ...
            north_test_i, north_test_j, slope(north_test_i, north_test_j), ...
            aspect(north_test_i, north_test_j));
end

if ~isempty(south_test_i)
    fprintf('南坡测试点: [%d,%d], 坡度=%.2f°, 坡向=%.2f°\n', ...
            south_test_i, south_test_j, slope(south_test_i, south_test_j), ...
            aspect(south_test_i, south_test_j));
    fprintf(log_fid, '南坡测试点: [%d,%d], 坡度=%.2f°, 坡向=%.2f°\n', ...
            south_test_i, south_test_j, slope(south_test_i, south_test_j), ...
            aspect(south_test_i, south_test_j));
end

% 如果启用调试模式，生成地形参数可视化
if debug_mode
    fprintf('生成地形参数可视化...\n');
    fprintf(log_fid, '生成地形参数可视化...\n');
    
    figure('Name', '地形参数可视化', 'Position', [100, 100, 900, 700]);
    
    % DEM可视化
    subplot(2, 2, 1);
    imagesc(dem);
    title('DEM高程');
    colorbar;
    axis image;
    
    % 坡度可视化
    subplot(2, 2, 2);
    imagesc(slope);
    title('坡度 (°)');
    colorbar;
    axis image;
    
    % 坡向可视化
    subplot(2, 2, 3);
    % 创建环形色彩映射，以便0°和360°使用相同颜色
    hsv_map = hsv(360);
    aspect_vis = aspect;
    aspect_vis(isnan(aspect_vis)) = 0; % 用于显示目的
    aspect_vis = mod(round(aspect_vis), 360) + 1; % 转换为1-360范围的索引
    aspect_rgb = ind2rgb(aspect_vis, hsv_map);
    
    % 显示坡向RGB图像
    image(aspect_rgb);
    title('坡向 (°)');
    axis image;
    
    % 添加坡向色标
    colormap_ax = axes('Position', [0.48 0.13 0.1 0.1]);
    [x, y] = meshgrid(1:360, 1:20);
    z = x;
    surf(x, y, zeros(size(z)), z, 'EdgeColor', 'none');
    view(2);
    set(colormap_ax, 'XTick', [1 90 180 270 360], 'XTickLabel', {'N', 'E', 'S', 'W', 'N'}, ...
        'YTick', [], 'Box', 'on');
    colormap(colormap_ax, hsv);
    
    % 天空视野因子可视化
    subplot(2, 2, 4);
    imagesc(svf);
    title('天空视野因子');
    colorbar;
    axis image;
    
    % 保存图像
    saveas(gcf, fullfile(output_dir, 'terrain_parameters.png'));
    fprintf('已保存地形参数可视化到: %s\n', ...
            fullfile(output_dir, 'terrain_parameters.png'));
    fprintf(log_fid, '已保存地形参数可视化到: %s\n', ...
            fullfile(output_dir, 'terrain_parameters.png'));
    
    % 创建坡向分区可视化
    figure('Name', '坡向分区', 'Position', [100, 100, 700, 600]);
    aspect_zones = zeros(size(dem));
    aspect_zones(north_slope_mask) = 1; % 北坡
    aspect_zones(east_slope_mask) = 2;  % 东坡
    aspect_zones(south_slope_mask) = 3; % 南坡
    aspect_zones(west_slope_mask) = 4;  % 西坡
    
    % 定制颜色映射
    zone_cmap = [0.7 0.7 0.7;   % 灰色 - 其他区域
                 0 0 1;         % 蓝色 - 北坡
                 1 0.5 0;       % 橙色 - 东坡
                 1 0 0;         % 红色 - 南坡
                 0 0.8 0];      % 绿色 - 西坡
    
    imagesc(aspect_zones);
    colormap(zone_cmap);
    caxis([-0.5 4.5]);
    title('坡向分区');
    axis image;
    colorbar('Ticks', [0 1 2 3 4], 'TickLabels', {'其他', '北坡', '东坡', '南坡', '西坡'});
    
    % 保存图像
    saveas(gcf, fullfile(output_dir, 'aspect_zones.png'));
    fprintf('已保存坡向分区可视化到: %s\n', ...
            fullfile(output_dir, 'aspect_zones.png'));
    fprintf(log_fid, '已保存坡向分区可视化到: %s\n', ...
            fullfile(output_dir, 'aspect_zones.png'));
end

fprintf('====== 地形参数计算完成 ======\n');
fprintf(log_fid, '====== 地形参数计算完成 ======\n');

%% 3. 初始化辐射累积矩阵
total_direct = zeros(rows, cols, 'single');    % 直射辐射
total_diffuse = zeros(rows, cols, 'single');   % 散射辐射
total_reflected = zeros(rows, cols, 'single'); % 反射辐射
total_radiation = zeros(rows, cols, 'single'); % 总辐射

% ===============================================================================
% 【云量数据插值和匹配函数】
% ===============================================================================
    function [direct_factor, diffuse_factor, current_cloud] = get_cloud_factors_from_data(time_step, total_steps)
    % 根据时间步获取对应的云量修正因子
    % 输入:
    %   time_step - 当前时间步
    %   total_steps - 总时间步数
    % 输出:
    %   direct_factor - 直射辐射修正因子 (0-1)
    %   diffuse_factor - 散射辐射修正因子 (≥1)
    %   current_cloud - 当前云量百分比
    
    % 计算当前对应的云量数据索引
    if strcmp(time_resolution, 'hourly')
        % 如果太阳位置是小时数据，将其映射到日数据
        current_day = ceil(time_step * height(cloud_table) / total_steps);
    else
        % 如果太阳位置是日数据，直接对应
        current_day = time_step;
    end
    
    % 确保索引在有效范围内
    current_day = max(1, min(height(cloud_table), current_day));
    
    % 获取对应日期的云量数据
    current_cloud = cloud_table.total_cloud(current_day);
    
    % 将云量百分比转换为分数 (0-1)
    cloud_fraction = current_cloud / 100;
    
    % 【修正】基于云量计算辐射修正因子（使用优化的经验公式）
    % 直射辐射受云层强烈影响，使用非线性衰减
    direct_factor = max(0.05, (1 - cloud_fraction) ^ 0.7);  % 修正：0.9 -> 0.7
    
    % 散射辐射在多云时有所增强（云层散射效应）
    diffuse_factor = 1 + cloud_fraction * 0.3;  % 修正：0.25 -> 0.3
    
    % 确保因子在合理范围内
    direct_factor = max(0.05, min(1.0, direct_factor));
    diffuse_factor = max(1.0, min(2.0, diffuse_factor));
end

%% 4. 主计算循环
fprintf('\n====== 开始太阳辐射计算（集成云量修正）======\n');
fprintf(log_fid, '\n====== 开始太阳辐射计算（集成云量修正）======\n');

% ===============================================================================
% 【动态辐射计算参数】- 修改部分：使用传入的参数或默认值
% ===============================================================================
if nargin >= 6 && ~isempty(custom_params)
    % 使用GUI传入的参数
    DIRECT_RADIATION_CLEAR = custom_params.direct;
    DIFFUSE_RADIATION_CLEAR = custom_params.diffuse;
    ALBEDO = custom_params.albedo;
    TIME_INTERVAL = custom_params.interval;
    
    fprintf('使用自定义参数:\n');
    fprintf(log_fid, '使用自定义参数:\n');
else
    % 使用默认参数
    DIRECT_RADIATION_CLEAR = 194.1;   % 晴天水平面直射辐射基准 (W/m²)
    DIFFUSE_RADIATION_CLEAR = 79.9;   % 晴天水平面散射辐射基准 (W/m²)
    ALBEDO = 0.3;                     % 地表反照率
    TIME_INTERVAL = 0.5;              % 时间间隔（小时）
    
    fprintf('使用默认参数:\n');
    fprintf(log_fid, '使用默认参数:\n');
end

fprintf('使用以下晴天基准参数（将根据云量动态调整）:\n');
fprintf('  - 晴天直射辐射基准: %.1f W/m²\n', DIRECT_RADIATION_CLEAR);
fprintf('  - 晴天散射辐射基准: %.1f W/m²\n', DIFFUSE_RADIATION_CLEAR);
fprintf('  - 地表反照率: %.2f\n', ALBEDO);
fprintf('  - 时间间隔: %.1f 小时（适应每日云量数据）\n', TIME_INTERVAL);

fprintf(log_fid, '使用以下晴天基准参数:\n');
fprintf(log_fid, '  - 晴天直射辐射基准: %.1f W/m²\n', DIRECT_RADIATION_CLEAR);
fprintf(log_fid, '  - 晴天散射辐射基准: %.1f W/m²\n', DIFFUSE_RADIATION_CLEAR);
fprintf(log_fid, '  - 地表反照率: %.2f\n', ALBEDO);
fprintf(log_fid, '  - 时间间隔: %.1f 小时\n', TIME_INTERVAL);

% 记录每个时间步的统计数据以供验证（添加云量相关字段）
time_stats = struct('TimeStep', {}, 'Altitude', {}, 'Azimuth', {}, ...
                   'CloudCover', {}, 'DirectFactor', {}, 'DiffuseFactor', {}, ...
                   'NorthRad', {}, 'SouthRad', {}, 'EastRad', {}, 'WestRad', {}, ...
                   'ShadowPercent', {});

% 如果开启调试模式，生成辐射过程可视化所需的额外变量
if debug_mode
    % 选择关键时间点进行可视化（清晨、上午、正午、下午、傍晚）
    day_steps = find(alt_az.Altitude > 0);
    if length(day_steps) >= 5
        viz_indices = round(linspace(day_steps(1), day_steps(end), 5));
    else
        viz_indices = day_steps;
    end
    
    % 为每个可视化时间点创建数据存储结构，包含云量信息
    viz_data = struct('TimeStep', {}, 'Altitude', {}, 'Azimuth', {}, ...
                     'CloudCover', {}, 'DirectFactor', {}, 'DiffuseFactor', {}, ...
                     'Direct', {}, 'Diffuse', {}, 'Total', {}, 'Shadow', {});
end

for i = 1:height(alt_az)
    % 当前太阳位置
    altitude = alt_az.Altitude(i);
    azimuth = alt_az.Azimuth(i);
    
    % 跳过夜间（太阳高度角小于等于0）
    if altitude <= 0
        fprintf('时间步 %d: 太阳高度角 = %.2f°, 跳过夜间计算\n', i, altitude);
        fprintf(log_fid, '时间步 %d: 太阳高度角 = %.2f°, 跳过夜间计算\n', i, altitude);
        continue;
    end
    
    % ===============================================================================
    % 【获取当前时间步的云量修正因子】
    % ===============================================================================
    [direct_factor, diffuse_factor, current_cloud] = get_cloud_factors_from_data(i, height(alt_az));
    
    % 应用云量修正计算实际辐射参数
    DIRECT_RADIATION_ACTUAL = DIRECT_RADIATION_CLEAR * direct_factor;
    DIFFUSE_RADIATION_ACTUAL = DIFFUSE_RADIATION_CLEAR * diffuse_factor;
    
    % 计算阴影
    fprintf('时间步 %d: 计算阴影 [太阳位置: 高度角=%.2f°, 方位角=%.2f°] [云量=%.1f%%]...', ...
            i, altitude, azimuth, current_cloud);
    shadow_mask = compute_shadow_mask(dem, azimuth, altitude);
    shadow_percent = mean(shadow_mask(:)) * 100;
    fprintf('完成 (阴影覆盖率: %.1f%%)\n', shadow_percent);
    
    % 增强的日志记录，包含云量信息
    fprintf(log_fid, '时间步 %d: 太阳位置 [%.2f°, %.2f°], [云量=%.1f%%, 直射因子=%.3f, 散射因子=%.3f], 阴影覆盖率: %.1f%%\n', ...
            i, altitude, azimuth, current_cloud, direct_factor, diffuse_factor, shadow_percent);
    
    
% 计算辐射（使用修正后的辐射参数）
fprintf('时间步 %d: 计算辐射分量 [实际直射=%.1f W/m², 实际散射=%.1f W/m²]...', ...
        i, DIRECT_RADIATION_ACTUAL, DIFFUSE_RADIATION_ACTUAL);
[direct, diffuse, reflected, total] = compute_radiation(...
    dem, slope, aspect, svf, shadow_mask, azimuth, altitude, ...
    DIRECT_RADIATION_ACTUAL, DIFFUSE_RADIATION_ACTUAL, ALBEDO);
fprintf('完成\n');

% 计算各坡向区域的平均辐射
north_avg = NaN;
south_avg = NaN;
east_avg = NaN;
west_avg = NaN;

if sum(north_slope_mask(:)) > 0
    north_avg = mean(total(north_slope_mask));
end
if sum(south_slope_mask(:)) > 0
    south_avg = mean(total(south_slope_mask));
end
if sum(east_slope_mask(:)) > 0
    east_avg = mean(total(east_slope_mask));
end
if sum(west_slope_mask(:)) > 0
    west_avg = mean(total(west_slope_mask));
end

% 【修正后的调试代码位置】- 移动到计算完 north_avg 等变量之后
if altitude > 45 && abs(azimuth - 180) < 15  % 接近中午的高太阳角度
    fprintf('\n=== 关键时间点调试信息 ===\n');
    fprintf('时间步: %d, 太阳位置: [高度角=%.2f°, 方位角=%.2f°]\n', i, altitude, azimuth);
    fprintf('云量: %.1f%%, 直射因子: %.3f, 散射因子: %.3f\n', current_cloud, direct_factor, diffuse_factor);
    
    % 检查南北坡测试点
    if ~isempty(north_test_i) && ~isempty(south_test_i)
        north_cos = calculate_cos_incidence(slope(north_test_i, north_test_j), ...
                                          aspect(north_test_i, north_test_j), azimuth, altitude);
        south_cos = calculate_cos_incidence(slope(south_test_i, south_test_j), ...
                                          aspect(south_test_i, south_test_j), azimuth, altitude);
        
        fprintf('北坡测试点: 坡度=%.2f°, 坡向=%.2f°, 入射角余弦=%.4f, 阴影=%d, 辐射=%.2f W/m²\n', ...
                slope(north_test_i, north_test_j), aspect(north_test_i, north_test_j), ...
                north_cos, shadow_mask(north_test_i, north_test_j), total(north_test_i, north_test_j));
        
        fprintf('南坡测试点: 坡度=%.2f°, 坡向=%.2f°, 入射角余弦=%.4f, 阴影=%d, 辐射=%.2f W/m²\n', ...
                slope(south_test_i, south_test_j), aspect(south_test_i, south_test_j), ...
                south_cos, shadow_mask(south_test_i, south_test_j), total(south_test_i, south_test_j));
        
        if south_cos < north_cos
            fprintf('*** 警告 ***: 南坡入射角余弦小于北坡！可能存在坡向计算问题\n');
        end
    end
    
    % 现在可以安全地使用 north_avg 和 south_avg
    if ~isnan(north_avg) && ~isnan(south_avg)
        fprintf('北坡平均辐射: %.2f W/m², 南坡平均辐射: %.2f W/m²\n', north_avg, south_avg);
        if south_avg < north_avg
            fprintf('*** 警告 ***: 南坡平均辐射小于北坡！\n');
        end
    end
    
    fprintf('===========================\n\n');
end

    % 记录详细的坡向辐射统计
    fprintf(log_fid, '  北坡平均辐射: %.2f W/m²\n', north_avg);
    fprintf(log_fid, '  南坡平均辐射: %.2f W/m²\n', south_avg);
    fprintf(log_fid, '  东坡平均辐射: %.2f W/m²\n', east_avg);
    fprintf(log_fid, '  西坡平均辐射: %.2f W/m²\n', west_avg);
    
    % 记录北坡和南坡测试点信息
    if ~isempty(north_test_i)
        fprintf(log_fid, '  北坡测试点: 入射角余弦=%.4f, 阴影=%d, 辐射=%.2f W/m²\n', ...
                calculate_cos_incidence(slope(north_test_i, north_test_j), aspect(north_test_i, north_test_j), azimuth, altitude), ...
                shadow_mask(north_test_i, north_test_j), total(north_test_i, north_test_j));
    end
    
    if ~isempty(south_test_i)
        fprintf(log_fid, '  南坡测试点: 入射角余弦=%.4f, 阴影=%d, 辐射=%.2f W/m²\n', ...
                calculate_cos_incidence(slope(south_test_i, south_test_j), aspect(south_test_i, south_test_j), azimuth, altitude), ...
                shadow_mask(south_test_i, south_test_j), total(south_test_i, south_test_j));
    end
    
    % 检查南北坡辐射比较
    if ~isnan(north_avg) && ~isnan(south_avg) && north_avg > 0 && south_avg > 0
        ns_ratio = south_avg / north_avg;
        fprintf(log_fid, '  南/北比值: %.2f\n', ns_ratio);
        
        % 检查比值的合理性，用于调试
        if ns_ratio < 1 && altitude > 30
            fprintf(log_fid, '  警告: 太阳高度角较高时南坡辐射低于北坡，可能有计算问题\n');
        end
    end
    
    % 保存当前时间步的统计数据，包含云量信息
    time_stat = struct('TimeStep', i, 'Altitude', altitude, 'Azimuth', azimuth, ...
                      'CloudCover', current_cloud, 'DirectFactor', direct_factor, 'DiffuseFactor', diffuse_factor, ...
                      'NorthRad', north_avg, 'SouthRad', south_avg, ...
                      'EastRad', east_avg, 'WestRad', west_avg, ...
                      'ShadowPercent', shadow_percent);
    time_stats(end+1) = time_stat;
    
    % 输出当前时间步的摘要信息（每10步或最后一步）
    if mod(i, 10) == 1 || i == height(alt_az)
        fprintf('时间步 %d 摘要: [高度角=%.2f°, 方位角=%.2f°, 云量=%.1f%%]\n', ...
                i, altitude, azimuth, current_cloud);
        
        if ~isnan(north_avg)
            fprintf('  - 北坡平均辐射: %.2f W/m²\n', north_avg);
        end
        if ~isnan(south_avg)
            fprintf('  - 南坡平均辐射: %.2f W/m²\n', south_avg);
        end
        if ~isnan(east_avg)
            fprintf('  - 东坡平均辐射: %.2f W/m²\n', east_avg);
        end
        if ~isnan(west_avg)
            fprintf('  - 西坡平均辐射: %.2f W/m²\n', west_avg);
        end
        
        fprintf('  - 直射修正: %.1f → %.1f W/m² (因子=%.3f)\n', ...
                DIRECT_RADIATION_CLEAR, DIRECT_RADIATION_ACTUAL, direct_factor);
        fprintf('  - 散射修正: %.1f → %.1f W/m² (因子=%.3f)\n', ...
                DIFFUSE_RADIATION_CLEAR, DIFFUSE_RADIATION_ACTUAL, diffuse_factor);
        
        if ~isnan(north_avg) && ~isnan(south_avg) && north_avg > 0 && south_avg > 0
            fprintf('  - 南/北比值: %.2f\n', south_avg/north_avg);
            
            % 检查南北比是否合理（在北半球，南坡通常接收更多辐射）
            if south_avg < north_avg && altitude > 20
                warning('南坡辐射小于北坡，可能存在计算问题！');
                fprintf(log_fid, '*** 警告 ***: 南坡辐射小于北坡 (%.2f < %.2f)\n', south_avg, north_avg);
            end
        end
    end
    
    % 如果是调试模式且当前时间步在可视化列表中，保存当前辐射分布
    if debug_mode && ismember(i, viz_indices)
        viz_entry = struct('TimeStep', i, 'Altitude', altitude, 'Azimuth', azimuth, ...
                          'CloudCover', current_cloud, 'DirectFactor', direct_factor, 'DiffuseFactor', diffuse_factor, ...
                          'Direct', direct, 'Diffuse', diffuse, 'Total', total, 'Shadow', shadow_mask);
        viz_data(end+1) = viz_entry;
    end
    
    % 累积辐射
    % 注意：根据时间分辨率调整累积值
    if strcmp(time_resolution, 'hourly')
        % 如果是小时数据，直接使用TIME_INTERVAL
        total_direct = total_direct + direct * TIME_INTERVAL;
        total_diffuse = total_diffuse + diffuse * TIME_INTERVAL;
        total_reflected = total_reflected + reflected * TIME_INTERVAL;
        total_radiation = total_radiation + total * TIME_INTERVAL;
    else
        % 如果是日数据，可能需要调整
        total_direct = total_direct + direct * TIME_INTERVAL;
        total_diffuse = total_diffuse + diffuse * TIME_INTERVAL;
        total_reflected = total_reflected + reflected * TIME_INTERVAL;
        total_radiation = total_radiation + total * TIME_INTERVAL;
    end
end

%% 5. 生成结果报告和输出
fprintf('\n====== 生成结果报告（包含云量影响分析）======\n');
fprintf(log_fid, '\n====== 生成结果报告（包含云量影响分析）======\n');

% ===============================================================================
% 【云量影响统计分析】
% ===============================================================================
fprintf('云量影响统计分析:\n');
fprintf(log_fid, '云量影响统计分析:\n');

if ~isempty(time_stats)
    cloud_values = [time_stats.CloudCover];
    cloud_factors_direct = [time_stats.DirectFactor];
    cloud_factors_diffuse = [time_stats.DiffuseFactor];
    
    fprintf('  - 计算期间平均云量: %.1f%%\n', mean(cloud_values));
    fprintf('  - 云量范围: %.1f%% - %.1f%%\n', min(cloud_values), max(cloud_values));
    fprintf('  - 平均直射修正因子: %.3f (辐射减少 %.1f%%)\n', ...
            mean(cloud_factors_direct), (1-mean(cloud_factors_direct))*100);
    fprintf('  - 平均散射增强因子: %.3f (辐射增加 %.1f%%)\n', ...
            mean(cloud_factors_diffuse), (mean(cloud_factors_diffuse)-1)*100);
    
    fprintf(log_fid, '计算期间平均云量: %.1f%%\n', mean(cloud_values));
    fprintf(log_fid, '云量范围: %.1f%% - %.1f%%\n', min(cloud_values), max(cloud_values));
    fprintf(log_fid, '平均直射修正因子: %.3f\n', mean(cloud_factors_direct));
    fprintf(log_fid, '平均散射增强因子: %.3f\n', mean(cloud_factors_diffuse));
end

% 计算各坡向的累积辐射统计
north_total = NaN;
south_total = NaN;
east_total = NaN;
west_total = NaN;

if sum(north_slope_mask(:)) > 0
    north_total = mean(total_radiation(north_slope_mask));
    fprintf('北坡累积平均辐射: %.2f Wh/m²\n', north_total);
    fprintf(log_fid, '北坡累积平均辐射: %.2f Wh/m²\n', north_total);
end

if sum(south_slope_mask(:)) > 0
    south_total = mean(total_radiation(south_slope_mask));
    fprintf('南坡累积平均辐射: %.2f Wh/m²\n', south_total);
    fprintf(log_fid, '南坡累积平均辐射: %.2f Wh/m²\n', south_total);
end

if sum(east_slope_mask(:)) > 0
    east_total = mean(total_radiation(east_slope_mask));
    fprintf('东坡累积平均辐射: %.2f Wh/m²\n', east_total);
    fprintf(log_fid, '东坡累积平均辐射: %.2f Wh/m²\n', east_total);
end

if sum(west_slope_mask(:)) > 0
    west_total = mean(total_radiation(west_slope_mask));
    fprintf('西坡累积平均辐射: %.2f Wh/m²\n', west_total);
    fprintf(log_fid, '西坡累积平均辐射: %.2f Wh/m²\n', west_total);
end

% 计算南北比
if ~isnan(north_total) && ~isnan(south_total) && north_total > 0 && south_total > 0
    ns_ratio = south_total / north_total;
    fprintf('南北坡辐射比值(南/北): %.2f\n', ns_ratio);
    fprintf(log_fid, '南北坡辐射比值(南/北): %.2f\n', ns_ratio);
    
    % 验证结果合理性
    if ns_ratio < 1
        warning(['南坡辐射低于北坡，结果可能有误！', ...
                '对于北半球，正常情况下南坡应接收更多辐射。']);
        fprintf(log_fid, '警告: 南坡辐射低于北坡，结果可能有误！对于北半球，正常情况下南坡应接收更多辐射。\n');
    end
end

% 保存结果为GeoTIFF
fprintf('\n保存结果...\n');
fprintf(log_fid, '\n保存结果...\n');

try
    geotiffwrite(fullfile(output_dir, 'radiation_direct.tif'), total_direct, geo_ref);
    geotiffwrite(fullfile(output_dir, 'radiation_diffuse.tif'), total_diffuse, geo_ref);
    geotiffwrite(fullfile(output_dir, 'radiation_reflected.tif'), total_reflected, geo_ref);
    geotiffwrite(fullfile(output_dir, 'radiation_total.tif'), total_radiation, geo_ref);
    geotiffwrite(fullfile(output_dir, 'sky_view_factor.tif'), svf, geo_ref);
    
    fprintf('成功保存GeoTIFF文件\n');
    fprintf(log_fid, '成功保存GeoTIFF文件\n');
catch ME
    
    warning('%s', sprintf('GeoTIFF保存失败: %s', ME.message));
    fprintf(log_fid, '警告: GeoTIFF保存失败: %s\n', ME.message);
    
    % 尝试保存为普通TIFF
    try
        % 转换为uint16进行TIFF保存（如果需要，进行重新缩放）
        direct_tiff = rescale_for_tiff(total_direct);
        diffuse_tiff = rescale_for_tiff(total_diffuse);
        reflected_tiff = rescale_for_tiff(total_reflected);
        total_tiff = rescale_for_tiff(total_radiation);
        
        imwrite(direct_tiff, fullfile(output_dir, 'radiation_direct.tif'));
        imwrite(diffuse_tiff, fullfile(output_dir, 'radiation_diffuse.tif'));
        imwrite(reflected_tiff, fullfile(output_dir, 'radiation_reflected.tif'));
        imwrite(total_tiff, fullfile(output_dir, 'radiation_total.tif'));
        
        fprintf('已保存为普通TIFF文件（重新缩放）\n');
        fprintf(log_fid, '已保存为普通TIFF文件（重新缩放）\n');
    catch ME2
        warning('%s', sprintf('普通TIFF保存也失败: %s', ME2.message));

% 其他类似位置也应该相应修改
        fprintf(log_fid, '警告: 普通TIFF保存也失败: %s\n', ME2.message);
        
        % 最后尝试 - 保存为.mat文件
        save(fullfile(output_dir, 'radiation_results.mat'), 'total_direct', 'total_diffuse', 'total_reflected', 'total_radiation');
        fprintf('已保存为MATLAB .mat文件\n');
        fprintf(log_fid, '已保存为MATLAB .mat文件\n');
    end
end

% 保存云量相关统计数据
if ~isempty(time_stats)
    % 保存详细的时间统计，包含云量信息
    stats_table = struct2table(time_stats);
    writetable(stats_table, fullfile(output_dir, 'radiation_time_stats_with_cloud.csv'));
    fprintf('已保存云量影响统计数据到: %s\n', fullfile(output_dir, 'radiation_time_stats_with_cloud.csv'));
    fprintf(log_fid, '已保存云量影响统计数据到: %s\n', fullfile(output_dir, 'radiation_time_stats_with_cloud.csv'));
end

% Plot annual radiation distribution
if debug_mode
    fprintf('\n生成年度辐射分布可视化...\n');
    fprintf(log_fid, '\n生成年度辐射分布可视化...\n');
    
    % Call the function to plot annual radiation distribution
    plot_annual_radiation_distribution(output_dir, alt_az, time_stats);
    
    fprintf('年度辐射分布可视化完成.\n');
    fprintf(log_fid, '年度辐射分布可视化完成.\n');
end

% 如果开启调试模式，生成包含云量信息的可视化
if debug_mode
    fprintf('\n生成包含云量信息的可视化结果...\n');
    fprintf(log_fid, '\n生成包含云量信息的可视化结果...\n');
    
    % ===============================================================================
    % 【云量影响分析图表】
    % ===============================================================================
    figure('Name', '云量对辐射的影响分析', 'Position', [100, 100, 1200, 800]);
    
    if ~isempty(time_stats)
        % 提取数据
        time_steps = [time_stats.TimeStep];
        cloud_covers = [time_stats.CloudCover];
        direct_factors = [time_stats.DirectFactor];
        diffuse_factors = [time_stats.DiffuseFactor];
        
        % 云量时间序列
        subplot(2, 2, 1);
        plot(time_steps, cloud_covers, 'b-', 'LineWidth', 2);
        title('云量时间变化');
        xlabel('时间步');
        ylabel('云量 (%)');
        grid on;
        
        % 直射辐射修正因子
        subplot(2, 2, 2);
        plot(time_steps, direct_factors, 'r-', 'LineWidth', 2);
        title('直射辐射修正因子');
        xlabel('时间步');
        ylabel('修正因子');
        grid on;
        
        % 云量与直射修正因子关系
        subplot(2, 2, 3);
        scatter(cloud_covers, direct_factors, 50, 'filled');
        title('云量 vs 直射辐射修正因子');
        xlabel('云量 (%)');
        ylabel('直射修正因子');
        grid on;
        
        % 云量与散射修正因子关系
        subplot(2, 2, 4);
        scatter(cloud_covers, diffuse_factors, 50, 'filled', 'g');
        title('云量 vs 散射辐射修正因子');
        xlabel('云量 (%)');
        ylabel('散射修正因子');
        grid on;
    end
    
    saveas(gcf, fullfile(output_dir, 'cloud_impact_analysis.png'));
    fprintf('已保存云量影响分析图表到: %s\n', fullfile(output_dir, 'cloud_impact_analysis.png'));
    fprintf(log_fid, '已保存云量影响分析图表到: %s\n', fullfile(output_dir, 'cloud_impact_analysis.png'));
    
    % 创建累积辐射可视化
    figure('Name', '累积辐射分布', 'Position', [100, 100, 900, 700]);
    
    % 直射辐射
    subplot(2, 2, 1);
    imagesc(total_direct);
    title('累积直射辐射 (Wh/m²)');
    colorbar;
    axis image;
    
    % 散射辐射
    subplot(2, 2, 2);
    imagesc(total_diffuse);
    title('累积散射辐射 (Wh/m²)');
    colorbar;
    axis image;
    
    % 反射辐射
    subplot(2, 2, 3);
    imagesc(total_reflected);
    title('累积反射辐射 (Wh/m²)');
    colorbar;
    axis image;
    
    % 总辐射
    subplot(2, 2, 4);
    imagesc(total_radiation);
    title('累积总辐射 (Wh/m²)');
    colorbar;
    axis image;
    
    % 保存图像
    saveas(gcf, fullfile(output_dir, 'accumulated_radiation.png'));
    fprintf('已保存累积辐射分布图表到: %s\n', fullfile(output_dir, 'accumulated_radiation.png'));
    fprintf(log_fid, '已保存累积辐射分布图表到: %s\n', fullfile(output_dir, 'accumulated_radiation.png'));
    
    % 生成坡向与辐射关系图
    figure('Name', '坡向与累积辐射关系', 'Position', [100, 100, 800, 600]);
    
    % 准备数据
    valid_mask = ~isnan(dem) & ~isnan(aspect) & ~isnan(total_radiation);
    aspect_valid = aspect(valid_mask);
    radiation_valid = total_radiation(valid_mask);
    
    % 坡向和辐射的散点图
    subplot(2, 1, 1);
    scatter(aspect_valid, radiation_valid, 5, 'b', 'filled', 'MarkerFaceAlpha', 0.2);
    hold on;
    
    % 使用移动平均计算坡向与辐射的关系曲线
    bins = 0:10:360;
    bin_means = zeros(size(bins));
    for bin = 1:length(bins)
        bin_center = bins(bin);
        bin_data = radiation_valid(aspect_valid >= bin_center-5 & aspect_valid < bin_center+5);
        if ~isempty(bin_data)
            bin_means(bin) = mean(bin_data);
        else
            if bin > 1
                bin_means(bin) = bin_means(bin-1);
            else
                bin_means(bin) = 0;
            end
        end
    end
    
    % 绘制平均辐射曲线
    plot(bins, bin_means, 'r-', 'LineWidth', 2);
    
    % 添加关键方向标记
    xline(0, 'k--');   % 北
    xline(90, 'k--');  % 东
    xline(180, 'k--'); % 南
    xline(270, 'k--'); % 西
    xline(360, 'k--'); % 北
    
    % 设置图表属性
    title('坡向与累积辐射的关系');
    xlabel('坡向角度 (°)');
    ylabel('累积辐射 (Wh/m²)');
    xlim([0 360]);
    xticks([0 90 180 270 360]);
    xticklabels({'北(0°)', '东(90°)', '南(180°)', '西(270°)', '北(360°)'});
    grid on;
    
    % 坡度与辐射的关系
    subplot(2, 1, 2);
    slope_valid = slope(valid_mask);
    scatter(slope_valid, radiation_valid, 5, 'g', 'filled', 'MarkerFaceAlpha', 0.2);
    hold on;
    
    % 计算坡度与辐射的关系曲线
    slope_bins = 0:5:90;
    slope_means = zeros(size(slope_bins));
    for bin = 1:length(slope_bins)
        bin_center = slope_bins(bin);
        bin_data = radiation_valid(slope_valid >= bin_center-2.5 & slope_valid < bin_center+2.5);
        if ~isempty(bin_data)
            slope_means(bin) = mean(bin_data);
        else
            if bin > 1
                slope_means(bin) = slope_means(bin-1);
            else
                slope_means(bin) = 0;
            end
        end
    end
    
    % 绘制平均辐射曲线
    plot(slope_bins, slope_means, 'r-', 'LineWidth', 2);
    
    % 设置图表属性
    title('坡度与累积辐射的关系');
    xlabel('坡度 (°)');
    ylabel('累积辐射 (Wh/m²)');
    xlim([0 90]);
    grid on;
    
    % 保存图像
    saveas(gcf, fullfile(output_dir, 'aspect_slope_radiation_relationship.png'));
    fprintf('已保存坡向与辐射关系图表到: %s\n', ...
            fullfile(output_dir, 'aspect_slope_radiation_relationship.png'));
    fprintf(log_fid, '已保存坡向与辐射关系图表到: %s\n', ...
            fullfile(output_dir, 'aspect_slope_radiation_relationship.png'));
    
    % 生成不同时间点的辐射分布可视化
    if ~isempty(viz_data)
        fprintf('生成不同时间点的辐射分布可视化...\n');
        fprintf(log_fid, '生成不同时间点的辐射分布可视化...\n');
        
        for v = 1:length(viz_data)
            vd = viz_data(v);
            
            % 创建单个时间点的可视化
            figure('Name', sprintf('时间步 %d 辐射分布', vd.TimeStep), 'Position', [100, 100, 800, 700]);
            
            % 直射辐射
            subplot(2, 2, 1);
            imagesc(vd.Direct);
            title(sprintf('直射辐射 (时间步 %d)\n高度角=%.1f°, 方位角=%.1f°, 云量=%.1f%%', ...
                  vd.TimeStep, vd.Altitude, vd.Azimuth, vd.CloudCover));
            colorbar;
            axis image;
            
            % 散射辐射
            subplot(2, 2, 2);
            imagesc(vd.Diffuse);
            title(sprintf('散射辐射\n修正因子=%.3f', vd.DiffuseFactor));
            colorbar;
            axis image;
            
            % 总辐射
            subplot(2, 2, 3);
            imagesc(vd.Total);
            title('总辐射');
            colorbar;
            axis image;
            
            % 阴影分布
            subplot(2, 2, 4);
            imagesc(vd.Shadow);
            title(sprintf('阴影分布 (阴影率=%.1f%%)', mean(vd.Shadow(:))*100));
            axis image;
            colormap(gca, [1 1 1; 0.3 0.3 0.3]); % 白色=无阴影，灰色=阴影
            
            % 保存图像
            saveas(gcf, fullfile(output_dir, sprintf('radiation_timestep_%03d.png', vd.TimeStep)));
        end
        
        fprintf('已保存 %d 个时间点的辐射分布可视化\n', length(viz_data));
        fprintf(log_fid, '已保存 %d 个时间点的辐射分布可视化\n', length(viz_data));
    end
end

% 关闭日志文件
if log_fid ~= 1
    fclose(log_fid);
end

fprintf('====== 带云量修正的计算完成! ======\n');
fprintf('结果已保存至: %s\n', output_dir);
fprintf('本次计算已集成每日云量数据（支持CSV和TXT格式），实现真实天气条件下的太阳辐射模拟\n');
end

%% ===== 辅助函数 =====

function [fx, fy] = gradient_horn(dem, cell_size_x, cell_size_y)
% 使用Horn方法计算地形梯度
% 比简单的gradient()更稳健的方法
% 参考: Horn, B. (1981). Hill Shading and the Reflectance Map

[rows, cols] = size(dem);
fx = zeros(rows, cols);
fy = zeros(rows, cols);

% 对每个内部像素，使用3x3邻域
for i = 2:rows-1
    for j = 2:cols-1
        % Horn方法，按距离加权
        fx(i,j) = ((dem(i-1,j+1) + 2*dem(i,j+1) + dem(i+1,j+1)) - ...
                   (dem(i-1,j-1) + 2*dem(i,j-1) + dem(i+1,j-1))) / (8 * cell_size_x);
                
        fy(i,j) = ((dem(i+1,j-1) + 2*dem(i+1,j) + dem(i+1,j+1)) - ...
                   (dem(i-1,j-1) + 2*dem(i-1,j) + dem(i-1,j+1))) / (8 * cell_size_y);
    end
end

% 处理边缘
fx(1,:) = fx(2,:);
fx(rows,:) = fx(rows-1,:);
fx(:,1) = fx(:,2);
fx(:,cols) = fx(:,cols-1);

fy(1,:) = fy(2,:);
fy(rows,:) = fy(rows-1,:);
fy(:,1) = fy(:,2);
fy(:,cols) = fy(:,cols-1);
end

function svf = calculate_sky_view_factor(dem, slope)
% 计算天空视野因子(Sky View Factor)
% 简化方法：使用半球公式近似

[rows, cols] = size(dem);
svf = zeros(rows, cols);

for i = 1:rows
    for j = 1:cols
        if isnan(dem(i,j))
            svf(i,j) = NaN;
        else
            % 改进的SVF计算，使用半球公式
            slope_rad = deg2rad(slope(i,j));
            svf(i,j) = 0.5 * (1 + cos(slope_rad)); % 比简单的cos(slope)更准确的公式
        end
    end
end
end

function shadow_mask = compute_shadow_mask(dem, azimuth, altitude)
% 计算给定太阳位置下的阴影掩膜
% 输入:
%   dem - 数字高程模型
%   azimuth - 太阳方位角 (度)，北方为0，顺时针增加
%   altitude - 太阳高度角 (度)
% 输出:
%   shadow_mask - 与dem大小相同的逻辑数组，true表示阴影区域

[rows, cols] = size(dem);
shadow_mask = false(rows, cols);

% 阴影计算前检查
if altitude <= 0
    % 太阳低于地平线，全部为阴影
    shadow_mask(:,:) = true;
    return;
end

% 角度转换为弧度
azimuth_rad = deg2rad(azimuth);
altitude_rad = deg2rad(altitude);

% 估计单元格大小
cell_size = 30; % 默认为30米

% 太阳方向来的光线
dx = -sin(azimuth_rad);  % 反方向
dy = cos(azimuth_rad);   % 反方向

% 估计最大搜索步数
elevation_range = max(dem(:)) - min(dem(~isnan(dem(:))));
tan_alt = tan(altitude_rad);
if tan_alt > 0
    max_steps = ceil(elevation_range / (tan_alt * cell_size)) + 10;
else
    max_steps = 1000; % 安全值
end

% 尝试使用并行计算加速阴影计算
try
    % 检查是否可用并行计算
    if license('test', 'Distrib_Computing_Toolbox') && ~isempty(gcp('nocreate'))
        parfor i = 1:rows
            row_shadow = calculate_row_shadow(i, cols, dem, dx, dy, altitude_rad, max_steps, cell_size);
            shadow_mask(i,:) = row_shadow;
        end
    else
        for i = 1:rows
            row_shadow = calculate_row_shadow(i, cols, dem, dx, dy, altitude_rad, max_steps, cell_size);
            shadow_mask(i,:) = row_shadow;
        end
    end
catch
    % 如果并行处理失败，回退到简单方法
    for i = 1:rows
        for j = 1:cols
            if isnan(dem(i,j))
                continue;
            end
            
            % 从当前点开始沿光线反方向搜索
            current_elev = dem(i,j);
            x = j;
            y = i;
            is_shadowed = false;
            
            % 沿光线反方向步进搜索
            for step = 1:max_steps
                x = x + dx;
                y = y + dy;
                
                % 超出DEM范围则停止
                if x < 1 || x > cols || y < 1 || y > rows
                    break;
                end
                
                % 获取整数位置
                x_int = round(x);
                y_int = round(y);
                
                % 确保在边界内
                if x_int < 1 || x_int > cols || y_int < 1 || y_int > rows
                    continue;
                end
                
                % 检查该点的高程
                if ~isnan(dem(y_int, x_int))
                    ray_height = current_elev + step * cell_size * tan(altitude_rad);
                    if dem(y_int, x_int) > ray_height
                        is_shadowed = true;
                        break;
                    end
                end
            end
            
            shadow_mask(i,j) = is_shadowed;
        end
    end
end
end

function row_shadow = calculate_row_shadow(i, cols, dem, dx, dy, altitude_rad, max_steps, cell_size)
% 计算单行阴影的辅助函数（用于并行计算）
% 同样需要修正光线方向
row_shadow = false(1, cols);
for j = 1:cols
    if isnan(dem(i,j))
        continue;
    end
    
    % 从当前点开始沿光线反方向搜索
    current_elev = dem(i,j);
    x = j;
    y = i;
    is_shadowed = false;
    
    % 沿光线反方向步进搜索
    for step = 1:max_steps
        x = x + dx;
        y = y + dy;
        
        % 超出DEM范围则停止
        if x < 1 || x > cols || y < 1 || y > size(dem, 1)
            break;
        end
        
        % 获取整数位置
        x_int = round(x);
        y_int = round(y);
        
        % 确保在边界内
        if x_int < 1 || x_int > cols || y_int < 1 || y_int > size(dem, 1)
            continue;
        end
        
        % 检查该点的高程
        if ~isnan(dem(y_int, x_int))
            ray_height = current_elev + step * cell_size * tan(altitude_rad);
            if dem(y_int, x_int) > ray_height
                is_shadowed = true;
                break;
            end
        end
    end
    
    row_shadow(j) = is_shadowed;
end
end

% 修正2：辐射计算函数中的直射辐射部分（在 calculate_radiation_pro.m 中）
function [direct, diffuse, reflected, total] = compute_radiation(...
    dem, slope, aspect, svf, shadow_mask, azimuth, altitude, ...
    direct_flat, diffuse_flat, albedo)
% 计算辐射分量
% 输入:
%   dem - 数字高程模型
%   slope - 坡度 (度)
%   aspect - 坡向 (度)，北方为0，顺时针增加
%   svf - 天空视野因子
%   shadow_mask - 阴影掩膜
%   azimuth - 太阳方位角 (度)
%   altitude - 太阳高度角 (度)
%   direct_flat - 水平面直射辐射 (W/m²)
%   diffuse_flat - 水平面散射辐射 (W/m²)
%   albedo - 地表反照率
% 输出:
%   direct - 直射辐射
%   diffuse - 散射辐射
%   reflected - 反射辐射
%   total - 总辐射

[rows, cols] = size(dem);
direct = zeros(rows, cols, 'single');
diffuse = zeros(rows, cols, 'single');
reflected = zeros(rows, cols, 'single');
total = zeros(rows, cols, 'single');

% 检查shadow_mask尺寸
[shadow_rows, shadow_cols] = size(shadow_mask);
if shadow_rows ~= rows || shadow_cols ~= cols
    warning('阴影掩码尺寸(%dx%d)与DEM尺寸(%dx%d)不匹配！调整阴影掩码大小。', ...
            shadow_rows, shadow_cols, rows, cols);
    
    % 创建正确大小的掩码
    temp_mask = false(rows, cols);
    
    % 复制共同区域
    common_rows = min(rows, shadow_rows);
    common_cols = min(cols, shadow_cols);
    temp_mask(1:common_rows, 1:common_cols) = shadow_mask(1:common_rows, 1:common_cols);
    shadow_mask = temp_mask;
end

% 计算每个像元的辐射量
for i = 1:rows
    for j = 1:cols
        if isnan(dem(i,j))
            direct(i,j) = NaN;
            diffuse(i,j) = NaN;
            reflected(i,j) = NaN;
            total(i,j) = NaN;
            continue;
        end
        
        % 获取坡度、坡向和天空视野因子
        slope_deg = slope(i,j);
        aspect_deg = aspect(i,j);
        view_factor = svf(i,j);
        
        % 计算太阳入射角余弦值
        cos_incidence = calculate_cos_incidence(slope_deg, aspect_deg, azimuth, altitude);
        
        % 计算直射辐射（考虑阴影）
        if shadow_mask(i,j)
            direct(i,j) = 0; % 阴影区域没有直射辐射
        else
            % 【修正】直射辐射计算公式
            direct(i,j) = direct_flat * max(0, cos_incidence);
        end
        
        % 计算散射辐射（使用天空视野因子）
        diffuse(i,j) = diffuse_flat * view_factor;
        
        % 计算反射辐射
        reflected(i,j) = albedo * (direct_flat + diffuse_flat) * (1 - view_factor);
        
        % 计算总辐射
        total(i,j) = direct(i,j) + diffuse(i,j) + reflected(i,j);
    end
end
end

function cos_incidence = calculate_cos_incidence(slope_deg, aspect_deg, azimuth, altitude)
% 计算太阳光线与斜坡的入射角余弦值
% 输入:
%   slope_deg - 坡度 (度)
%   aspect_deg - 坡向 (度)，北方为0，顺时针增加
%   azimuth - 太阳方位角 (度)，北方为0，顺时针增加
%   altitude - 太阳高度角 (度)
% 输出:
%   cos_incidence - 入射角余弦值

% 转换为弧度
slope_rad = deg2rad(slope_deg);
aspect_rad = deg2rad(aspect_deg);
azimuth_rad = deg2rad(azimuth);
altitude_rad = deg2rad(altitude);

% 计算入射角余弦值
cos_incidence = cos(slope_rad) * sin(altitude_rad) + ...
               sin(slope_rad) * cos(altitude_rad) * cos(azimuth_rad - aspect_rad);

% 确保余弦值在有效范围内
cos_incidence = max(0, cos_incidence);
end

function [row, col] = find_test_point(dem, slope, aspect, mask)
% 寻找具有代表性的测试点（坡度适中，无NaN值）
% 输入:
%   dem - 数字高程模型
%   slope - 坡度数据
%   aspect - 坡向数据
%   mask - 区域掩码
% 输出:
%   row, col - 选中点的行列索引

row = [];
col = [];

% 如果掩膜为空，则返回空
if ~any(mask(:))
    return;
end

% 提取所有满足掩膜条件的点
[rows, cols] = find(mask);

% 如果点太少，直接返回第一个点
if length(rows) < 5
    row = rows(1);
    col = cols(1);
    return;
end

% 计算坡度范围
slope_values = slope(mask);
min_slope = min(slope_values);
max_slope = max(slope_values);
target_slope = min_slope + (max_slope - min_slope) * 0.5; % 选择中等坡度

% 寻找最接近目标坡度且无NaN值的点
best_diff = inf;
best_idx = 1;

for i = 1:length(rows)
    r = rows(i);
    c = cols(i);
    if isnan(dem(r,c)) || isnan(slope(r,c)) || isnan(aspect(r,c))
        continue;
    end
    
    diff = abs(slope(r,c) - target_slope);
    if diff < best_diff
        best_diff = diff;
        best_idx = i;
    end
end

row = rows(best_idx);
col = cols(best_idx);
end

function tiff_data = rescale_for_tiff(data)
% 重新缩放数据用于TIFF输出（0-65535范围）
valid_data = data(~isnan(data));
if isempty(valid_data)
    min_val = 0;
    max_val = 1;
else
    min_val = min(valid_data);
    max_val = max(valid_data);
end

% 应用缩放并转换为uint16
tiff_data = uint16((data - min_val) / (max_val - min_val + eps) * 65535);

% 将NaN替换为零
tiff_data(isnan(data)) = 0;
end

function plot_annual_radiation_distribution(output_dir, alt_az, time_stats)
% 绘制年度辐射分布图
% 输入:
%   output_dir - 输出目录
%   alt_az - 太阳位置数据
%   time_stats - 时间统计数据

try
    % 创建年度辐射分布分析图
    figure('Name', '年度辐射分布分析', 'Position', [100, 100, 1200, 800]);
    
    % 检查数据可用性
    if ~isempty(time_stats) && length(time_stats) > 0
        % 提取数据
        time_steps = [time_stats.TimeStep];
        altitudes = [time_stats.Altitude];
        azimuths = [time_stats.Azimuth];
        north_rads = [time_stats.NorthRad];
        south_rads = [time_stats.SouthRad];
        east_rads = [time_stats.EastRad];
        west_rads = [time_stats.WestRad];
      
        % 太阳轨迹图
        subplot(2, 3, 1);
        valid_sun = altitudes > 0;
        if any(valid_sun)
            scatter(azimuths(valid_sun), altitudes(valid_sun), 20, time_steps(valid_sun), 'filled');
            title('太阳轨迹图');
            xlabel('方位角 (°)');
            ylabel('高度角 (°)');
            colorbar;
            colormap(jet);
            grid on;
        end
     
        
        % 各坡向辐射时间序列
        subplot(2, 3, 2);
        if any(~isnan(north_rads))
            plot(time_steps, north_rads, 'b-', 'DisplayName', '北坡');
            hold on;
        end
        if any(~isnan(south_rads))
            plot(time_steps, south_rads, 'r-', 'DisplayName', '南坡');
            hold on;
        end
        if any(~isnan(east_rads))
            plot(time_steps, east_rads, 'g-', 'DisplayName', '东坡');
            hold on;
        end
        if any(~isnan(west_rads))
            plot(time_steps, west_rads, 'm-', 'DisplayName', '西坡');
        end
        title('各坡向辐射时间变化');
        xlabel('时间步');
        ylabel('辐射 (W/m²)');
        legend('show');
        grid on;
        
        % 辐射分布箱线图
        subplot(2, 3, 3);
        radiation_data = [];
        labels = {};
        if any(~isnan(north_rads))
            radiation_data = [radiation_data; north_rads(~isnan(north_rads))'];
            labels = [labels; repmat({'北坡'}, sum(~isnan(north_rads)), 1)];
        end
        if any(~isnan(south_rads))
            radiation_data = [radiation_data; south_rads(~isnan(south_rads))'];
            labels = [labels; repmat({'南坡'}, sum(~isnan(south_rads)), 1)];
        end
        if any(~isnan(east_rads))
            radiation_data = [radiation_data; east_rads(~isnan(east_rads))'];
            labels = [labels; repmat({'东坡'}, sum(~isnan(east_rads)), 1)];
        end
        if any(~isnan(west_rads))
            radiation_data = [radiation_data; west_rads(~isnan(west_rads))'];
            labels = [labels; repmat({'西坡'}, sum(~isnan(west_rads)), 1)];
        end
        
        if ~isempty(radiation_data)
            try
                boxplot(radiation_data, labels);
                title('各坡向辐射分布');
                ylabel('辐射 (W/m²)');
            catch
                % 如果boxplot不可用，使用直方图
                hist(radiation_data, 20);
                title('辐射分布直方图');
                xlabel('辐射 (W/m²)');
                ylabel('频次');
            end
        end
        
        % 云量影响分析
        if isfield(time_stats, 'CloudCover') && isfield(time_stats, 'DirectFactor')
            cloud_covers = [time_stats.CloudCover];
            direct_factors = [time_stats.DirectFactor];
            
            subplot(2, 3, 4);
            scatter(cloud_covers, direct_factors, 20, 'filled');
            title('云量对直射辐射的影响');
            xlabel('云量 (%)');
            ylabel('直射修正因子');
            grid on;
            
            subplot(2, 3, 5);
            if isfield(time_stats, 'DiffuseFactor')
                diffuse_factors = [time_stats.DiffuseFactor];
                scatter(cloud_covers, diffuse_factors, 20, 'filled', 'g');
                title('云量对散射辐射的影响');
                xlabel('云量 (%)');
                ylabel('散射修正因子');
                grid on;
            end
        end
        
        % 南北坡比值分析
        subplot(2, 3, 6);
        valid_ns = ~isnan(north_rads) & ~isnan(south_rads) & north_rads > 0 & south_rads > 0;
        if any(valid_ns)
            ns_ratio = south_rads(valid_ns) ./ north_rads(valid_ns);
            plot(time_steps(valid_ns), ns_ratio, 'ko-');
            title('南北坡辐射比值');
            xlabel('时间步');
            ylabel('南坡/北坡比值');
            grid on;
            ylim([0 5]); % 限制y轴范围避免异常值
        end
        
    else
        % 如果没有详细统计数据，使用基本的太阳位置数据
        subplot(1, 1, 1);
        valid_sun = alt_az.Altitude > 0;
        if any(valid_sun)
            scatter(alt_az.Azimuth(valid_sun), alt_az.Altitude(valid_sun), 20, 'filled');
            title('太阳轨迹图');
            xlabel('方位角 (°)');
            ylabel('高度角 (°)');
            grid on;
        end
    end
    
    % 保存图像
    saveas(gcf, fullfile(output_dir, 'annual_radiation_distribution.png'));
    fprintf('已保存年度辐射分布分析图到: %s\n', fullfile(output_dir, 'annual_radiation_distribution.png'));
    
catch ME
    warning('%s', sprintf('年度辐射分布可视化失败: %s', ME.message));
    
end
end