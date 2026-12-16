#import "BKMOverlay.h"
#import "BKMConfig.h"
#import "BKMInputTap.h"

// 让 RootViewController 的 view 默认穿透，不阻挡游戏触摸；只有自己添加的子视图可点击
@interface BKMPassthroughView : UIView
@end
@implementation BKMPassthroughView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
@end

@interface BKMOverlay () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UIButton *ball;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, assign) BOOL panelVisible;
@property (nonatomic, assign) CGPoint ballOrigin;
@property (nonatomic, strong) BKMKeyBinding *editingBinding;
@end

@implementation BKMOverlay

+ (instancetype)shared {
    static BKMOverlay *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [[self alloc] init]; });
    return instance;
}

- (void)install {
    if (self.window) return;

    CGRect screen = [UIScreen mainScreen].bounds;
    self.window = [[UIWindow alloc] initWithFrame:screen];
    self.window.windowLevel = UIWindowLevelAlert + 5;
    self.window.backgroundColor = [UIColor clearColor];
    self.window.hidden = NO;
    self.window.userInteractionEnabled = YES;

    // UIAlertController 需要一个 rootViewController 才能 present
    UIViewController *root = [[UIViewController alloc] init];
    root.view = [[BKMPassthroughView alloc] initWithFrame:screen];
    self.window.rootViewController = root;
    UIView *container = root.view;

    CGFloat ballSize = 52;
    self.ballOrigin = CGPointMake(screen.size.width - ballSize - 12, screen.size.height * 0.32);
    self.ball = [[UIButton alloc] initWithFrame:CGRectMake(self.ballOrigin.x, self.ballOrigin.y, ballSize, ballSize)];
    self.ball.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.62];
    self.ball.layer.cornerRadius = ballSize / 2;
    self.ball.layer.borderColor = [UIColor whiteColor].CGColor;
    self.ball.layer.borderWidth = 1.5;
    [self.ball setTitle:@"BKM" forState:UIControlStateNormal];
    [self.ball setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.ball.titleLabel.font = [UIFont boldSystemFontOfSize:13];

    [self.ball addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragBall:)];
    [self.ball addGestureRecognizer:pan];
    [container addSubview:self.ball];

    [self buildPanel];
    [container addSubview:self.panel];
    self.panel.hidden = YES;
}

- (void)buildPanel {
    CGRect screen = [UIScreen mainScreen].bounds;
    CGFloat width = MIN(420, screen.size.width - 24);
    CGFloat height = MIN(520, screen.size.height * 0.62);
    self.panel = [[UIView alloc] initWithFrame:CGRectMake((screen.size.width - width) / 2, (screen.size.height - height) / 2, width, height)];
    self.panel.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.86];
    self.panel.layer.cornerRadius = 14;
    self.panel.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.35].CGColor;
    self.panel.layer.borderWidth = 1;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 10, width - 28, 26)];
    title.text = @"BKM 键鼠映射 · 球球大作战";
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont boldSystemFontOfSize:15];
    [self.panel addSubview:title];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 36, width - 28, 34)];
    self.statusLabel.textColor = [UIColor colorWithRed:0.7 green:0.9 blue:1 alpha:1];
    self.statusLabel.font = [UIFont systemFontOfSize:11];
    self.statusLabel.numberOfLines = 2;
    self.statusLabel.text = @"点「取坐标」后点游戏画面设定位置 · 点键名可捕获按键";
    [self.panel addSubview:self.statusLabel];

    CGFloat toolbarY = 72;
    NSArray *titles = @[@"＋添加", @"取坐标", @"恢复默认", @"关闭"];
    NSArray *actions = @[@"add", @"pick", @"reset", @"close"];
    CGFloat btnWidth = (width - 28 - 3 * 6) / 4;
    for (NSInteger i = 0; i < titles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(14 + i * (btnWidth + 6), toolbarY, btnWidth, 30);
        [b setTitle:titles[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:11];
        b.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.14];
        b.layer.cornerRadius = 6;
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        b.tag = 100 + i;
        [b addTarget:self action:@selector(toolbarTapped:) forControlEvents:UIControlEventTouchUpInside];
        [b setAccessibilityLabel:actions[i]];
        [self.panel addSubview:b];
    }

    self.tableView = [[UITableView alloc] initWithFrame:CGRectMake(8, toolbarY + 38, width - 16, height - toolbarY - 46) style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = [[UIColor whiteColor] colorWithAlphaComponent:0.12];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"cell"];
    [self.panel addSubview:self.tableView];
}

- (void)setVisible:(BOOL)visible {
    self.window.hidden = !visible;
}

- (void)togglePanel {
    self.panelVisible = !self.panelVisible;
    self.panel.hidden = !self.panelVisible;
    if (self.panelVisible) {
        [self.window bringSubviewToFront:self.panel];
        [self.tableView reloadData];
    }
}

- (void)dragBall:(UIPanGestureRecognizer *)gesture {
    CGPoint translation = [gesture translationInView:self.window];
    CGPoint center = self.ball.center;
    center.x += translation.x;
    center.y += translation.y;
    CGFloat half = self.ball.bounds.size.width / 2;
    center.x = MAX(half + 4, MIN(self.window.bounds.size.width - half - 4, center.x));
    center.y = MAX(half + 4, MIN(self.window.bounds.size.height - half - 4, center.y));
    self.ball.center = center;
    [gesture setTranslation:CGPointZero inView:self.window];
}

#pragma mark - 工具栏

- (void)toolbarTapped:(UIButton *)sender {
    switch (sender.tag - 100) {
        case 0: [self addBinding]; break;
        case 1: [self pickCoordinate]; break;
        case 2: {
            [[BKMConfig shared] resetToDefaults];
            [self.tableView reloadData];
            [self flash:@"已恢复默认键位，请重新校准坐标"];
            break;
        }
        case 3: [self togglePanel]; break;
    }
}

- (void)flash:(NSString *)message {
    self.statusLabel.text = message;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self.statusLabel.text = @"点「取坐标」后点游戏画面设定位置 · 点键名可捕获按键";
    });
}

- (void)addBinding {
    BKMKeyBinding *b = [BKMKeyBinding new];
    b.label = @"新按键";
    b.action = BKMActionTypeTap;
    b.x = 0.5; b.y = 0.5; b.holdMs = 80;
    self.editingBinding = b;
    [self showEditorForBinding:b isNew:YES];
}

- (void)pickCoordinate {
    if (!self.editingBinding) {
        [self flash:@"请先点列表里要编辑的按键（或＋添加）"];
        return;
    }
    self.panel.hidden = YES;
    self.panelVisible = NO;
    __weak typeof(self) weakSelf = self;
    [BKMInputTap shared].waitingForCoordinate = YES;
    [BKMInputTap shared].coordinateHandler = ^(CGPoint normalizedPoint) {
        weakSelf.editingBinding.x = normalizedPoint.x;
        weakSelf.editingBinding.y = normalizedPoint.y;
        [[BKMConfig shared] save];
        weakSelf.panel.hidden = NO;
        weakSelf.panelVisible = YES;
        [weakSelf.tableView reloadData];
        [weakSelf flash:[NSString stringWithFormat:@"坐标已设为 %.3f, %.3f", normalizedPoint.x, normalizedPoint.y]];
    };
}

#pragma mark - 编辑弹窗

- (void)showEditorForBinding:(BKMKeyBinding *)binding isNew:(BOOL)isNew {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:isNew ? @"添加按键" : @"编辑按键"
                                                                  message:@"捕获键码、动作类型、坐标"
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = [[BKMConfig shared] displayNameForKeyCode:binding.keyCode];
        field.text = [NSString stringWithFormat:@"%ld", (long)binding.keyCode];
        field.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"标签";
        field.text = binding.label;
    }];

    NSArray *actionNames = @[@"单击 tap", @"长按 hold", @"连招 macro"];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"0=tap 1=hold 2=macro";
        field.text = [NSString stringWithFormat:@"%ld", (long)binding.action];
        field.keyboardType = UIKeyboardTypeNumberPad;
    }];
    #pragma unused(actionNames)

    __weak typeof(self) weakSelf = self;
    UIAlertAction *capture = [UIAlertAction actionWithTitle:@"捕获按键" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [BKMInputTap shared].waitingForKeyCode = YES;
        [BKMInputTap shared].keyCodeHandler = ^(NSInteger code) {
            weakSelf.editingBinding.keyCode = code;
            [weakSelf flash:[NSString stringWithFormat:@"已捕获键码 %ld (%@)", (long)code, [[BKMConfig shared] displayNameForKeyCode:code]]];
        };
    }];
    [alert addAction:capture];

    UIAlertAction *save = [UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UITextField *codeField = alert.textFields[0];
        UITextField *labelField = alert.textFields[1];
        UITextField *actionField = alert.textFields[2];
        binding.keyCode = codeField.text.integerValue;
        binding.label = labelField.text.length ? labelField.text : [[BKMConfig shared] displayNameForKeyCode:binding.keyCode];
        binding.action = (BKMActionType)actionField.text.integerValue;
        if (binding.holdMs <= 0) binding.holdMs = 80;
        if (binding.action == BKMActionTypeMacro && binding.steps.count == 0) {
            [weakSelf buildDefaultMacroForBinding:binding];
        }
        [[BKMConfig shared] addBinding:binding];
        [weakSelf.tableView reloadData];
        [weakSelf flash:@"已保存。点「取坐标」设定点击位置"];
    }];
    [alert addAction:save];

    UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil];
    [alert addAction:cancel];
    [self.window.rootViewController presentViewController:alert animated:YES completion:nil];
}

- (void)buildDefaultMacroForBinding:(BKMKeyBinding *)binding {
    NSMutableArray *steps = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        BKMMacroStep *tap = [BKMMacroStep new];
        tap.kind = @"tap"; tap.x = binding.x; tap.y = binding.y; tap.ms = 70;
        [steps addObject:tap];
        BKMMacroStep *wait = [BKMMacroStep new];
        wait.kind = @"wait"; wait.ms = 100;
        [steps addObject:wait];
    }
    binding.steps = steps;
}

#pragma mark - TableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [BKMConfig shared].bindings.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell" forIndexPath:indexPath];
    BKMKeyBinding *b = [BKMConfig shared].bindings[indexPath.row];
    NSString *actionName = b.action == BKMActionTypeTap ? @"tap" : (b.action == BKMActionTypeHold ? @"hold" : @"macro");
    cell.textLabel.text = [NSString stringWithFormat:@"%@ · %@ · x%.2f y%.2f",
                           [[BKMConfig shared] displayNameForKeyCode:b.keyCode], actionName, b.x, b.y];
    cell.textLabel.textColor = [UIColor whiteColor];
    cell.textLabel.font = [UIFont systemFontOfSize:12];
    cell.backgroundColor = [UIColor clearColor];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    BKMKeyBinding *b = [BKMConfig shared].bindings[indexPath.row];
    self.editingBinding = b;
    [self showEditorForBinding:b isNew:NO];
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return YES;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle == UITableViewCellEditingStyleDelete) {
        BKMKeyBinding *b = [BKMConfig shared].bindings[indexPath.row];
        [[BKMConfig shared] removeBinding:b];
        [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
    }
}

@end
